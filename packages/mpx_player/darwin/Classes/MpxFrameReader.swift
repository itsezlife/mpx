import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import mpx_core

#if os(iOS)
  import Flutter
#elseif os(macOS)
  import FlutterMacOS
#endif

/// The platform's frame readers (`PlayerFrameHostApi`): one asset image
/// generator per open video, on an asset of its own, so reading moves no
/// player.
///
/// Every method runs on the main thread.
final class MpxFrameReaders: PlayerFrameHostApi {
  private var readers: [Int64: MpxFrameReader] = [:]
  private var nextId: Int64 = 1

  func openFrames(source: NativePlayerSource) throws -> Int64 {
    guard let reader = MpxFrameReader(source: source) else {
      throw MpxFrameReader.unreadable("the source cannot be opened")
    }
    let id = nextId
    nextId += 1
    readers[id] = reader
    return id
  }

  func readFrame(
    request: NativeFrameRequest, completion: @escaping (Result<NativeFrame?, Error>) -> Void
  ) {
    guard let reader = readers[request.readerId] else { return completion(.success(nil)) }
    reader.read(request, completion: completion)
  }

  func cancelFrame(readerId: Int64) throws { readers[readerId]?.cancel() }

  func closeFrames(readerId: Int64) throws { readers.removeValue(forKey: readerId)?.close() }

  /// Closes every reader; their running requests answer nil.
  func closeAll() {
    readers.values.forEach { $0.close() }
    readers = [:]
  }
}

/// Reads single frames of one video, one at a time.
///
/// A frame comes upright (the track's transform applied), in standard range,
/// and with the colour values the player's texture holds, so one shown over
/// the paused player does not differ in tone. See [space(of:)].
final class MpxFrameReader {
  private final class Job {
    private var completion: ((Result<NativeFrame?, Error>) -> Void)?

    init(_ completion: @escaping (Result<NativeFrame?, Error>) -> Void) {
      self.completion = completion
    }

    var isDone: Bool { completion == nil }

    /// Answers once; whatever comes later is dropped.
    func finish(_ result: Result<NativeFrame?, Error>) {
      let answer = completion
      completion = nil
      answer?(result)
    }
  }

  static func unreadable(_ message: String) -> PigeonError {
    PigeonError(code: "unreadable", message: message, details: nil)
  }

  // How far a frame that need not be exact may be from its time. Without a
  // bound a video of few key frames answers a whole strip with one picture.
  private static let nearby = CMTime(value: 1, timescale: 1)

  // BT.709 as the system's video frames carry it. Core Graphics' own BT.709
  // has another transfer curve, so drawing in it would lift the shadows.
  private static let videoSpace: CGColorSpace? = {
    let bt709 =
      [
        kCVImageBufferColorPrimariesKey: kCVImageBufferColorPrimaries_ITU_R_709_2,
        kCVImageBufferTransferFunctionKey: kCVImageBufferTransferFunction_ITU_R_709_2,
        kCVImageBufferYCbCrMatrixKey: kCVImageBufferYCbCrMatrix_ITU_R_709_2,
      ] as CFDictionary
    return CVImageBufferCreateColorSpaceFromAttachments(bt709)?.takeRetainedValue()
  }()

  // The space to draw [image] in for the values the player's output gives,
  // as measured against it on a Mac and the iOS simulator. That output
  // converts to BT.709, except what it hands over as it is: on both, a video
  // that names no space; on a Mac, every one that is not wide-gamut. An HDR
  // frame is in BT.709 already ([toneMap]).
  private static func space(of image: CGImage) -> CGColorSpace? {
    guard let own = image.colorSpace, own.model == .rgb else { return videoSpace }
    #if os(macOS)
      let isHandedOver = !own.isWideGamutRGB
    #else
      let isHandedOver =
        own.name == CGColorSpace.sRGB || own.name == CGColorSpaceCreateDeviceRGB().name
    #endif
    return isHandedOver ? own : videoSpace
  }

  private static let microseconds: CMTimeScale = 1_000_000

  private let asset: AVURLAsset
  // Nil for a file on the device, which AVFoundation reads itself.
  private let loader: MpxResourceLoader?
  private let generator: AVAssetImageGenerator
  // Drawing a frame into bytes, off the main thread and the generator's.
  private let drawing = DispatchQueue(label: "dev.mpx.player.frames", qos: .userInitiated)
  private var job: Job?
  private var closed = false

  init?(source: NativePlayerSource) {
    if let file = source.fileUrl {
      guard let url = URL(string: file) else { return nil }
      loader = nil
      asset = AVURLAsset(url: url)
    } else {
      guard let api = HbcReaderApi(address: source.readerApi),
        let url = MpxResourceLoader.url(forKey: source.cacheKey)
      else { return nil }
      let loader = MpxResourceLoader(
        api: api, key: source.cacheKey, mimeType: source.mimeType, traceId: 0)
      self.loader = loader
      asset = AVURLAsset(url: url)
      asset.resourceLoader.setDelegate(loader, queue: loader.queue)
    }
    generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
  }

  func read(
    _ request: NativeFrameRequest, completion: @escaping (Result<NativeFrame?, Error>) -> Void
  ) {
    guard !closed else { return completion(.success(nil)) }
    // The Dart side asks for one at a time; a caller that does not is told.
    guard job == nil else {
      return completion(.failure(MpxFrameReader.unreadable("a frame is being read")))
    }
    let job = Job(completion)
    self.job = job
    asset.loadValuesAsynchronously(forKeys: ["tracks"]) { [weak self] in
      DispatchQueue.main.async { self?.generate(request, for: job) }
    }
  }

  /// Ends the frame being read, which answers nil.
  func cancel() {
    guard let job else { return }
    self.job = nil
    generator.cancelAllCGImageGeneration()
    job.finish(.success(nil))
  }

  func close() {
    closed = true
    cancel()
    asset.cancelLoading()
    loader?.close()
  }

  private func generate(_ request: NativeFrameRequest, for job: Job) {
    guard !job.isDone else { return }
    var failure: NSError?
    guard asset.statusOfValue(forKey: "tracks", error: &failure) == .loaded,
      let track = asset.tracks(withMediaType: .video).first
    else {
      let reason = failure?.localizedDescription ?? "it has no picture"
      return finish(job, .failure(MpxFrameReader.unreadable(reason)))
    }
    toneMap(track)
    let side = request.maxSide.map { CGFloat(max(1, $0)) }
    generator.maximumSize = side.map { CGSize(width: $0, height: $0) } ?? .zero
    let tolerance = request.exact ? CMTime.zero : MpxFrameReader.nearby
    generator.requestedTimeToleranceBefore = tolerance
    generator.requestedTimeToleranceAfter = tolerance
    let time = MpxFrameReader.clamp(request.positionUs, to: track)
    generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: time)]) {
      [weak self] _, image, actual, result, error in
      guard let self else { return }
      self.drawing.async {
        let answer = MpxFrameReader.answer(image, at: actual, side: side, result, error)
        DispatchQueue.main.async { self.finish(job, answer) }
      }
    }
  }

  // Has the frames of an HDR video brought to SDR as an effect chain does it,
  // which is the player's way: the generator's own is darker by some 7 of 255,
  // a jump between a paused picture and its frame.
  private func toneMap(_ track: AVAssetTrack) {
    guard generator.videoComposition == nil, track.hasMediaCharacteristic(.containsHDRVideo)
    else { return }
    let shape = MpxVideoTrack(track)
    // Without a compositor the generator's frame is still the right one.
    generator.videoComposition = try? MpxVideoCompositor.composition(
      over: shape, drawing: MpxVideoDrawing(map: MpxVideoFrameMap(of: shape)),
      size: shape.uprightSize)
  }

  private func finish(_ job: Job, _ result: Result<NativeFrame?, Error>) {
    if self.job === job { self.job = nil }
    job.finish(result)
  }

  // The time inside a piece of the picture's own track: past its last frame (a
  // longer sound track, the end itself) and in a gap of its edit list, as a
  // picture that begins late starts with, the generator fails. The frame
  // before shows there, or the first one where none is.
  private static func clamp(_ positionUs: Int64, to track: AVAssetTrack) -> CMTime {
    let time = CMTime(value: positionUs, timescale: microseconds)
    let pieces = track.segments.filter { !$0.isEmpty }.map { $0.timeMapping.target }
    let range = pieces.last { $0.start <= time } ?? pieces.first ?? track.timeRange
    let last = CMTimeSubtract(range.end, CMTime(value: 1, timescale: microseconds))
    return CMTimeMaximum(range.start, CMTimeMinimum(time, last))
  }

  private static func answer(
    _ image: CGImage?, at time: CMTime, side: CGFloat?,
    _ result: AVAssetImageGenerator.Result, _ error: Error?
  ) -> Result<NativeFrame?, Error> {
    guard result == .succeeded, let image else {
      if result == .cancelled { return .success(nil) }
      return .failure(unreadable(error?.localizedDescription ?? "no frame"))
    }
    let bound = side.map(Double.init) ?? .infinity
    guard let space = space(of: image),
      let pixels = MpxPixels(of: image, maxWidth: bound, maxHeight: bound, space: space)
    else { return .failure(unreadable("the frame could not be drawn")) }
    // Rounded up: a time cut to the microsecond below would name the frame
    // before when it is asked for again.
    let shown = CMTimeConvertScale(
      time, timescale: microseconds, method: .roundTowardPositiveInfinity)
    return .success(
      NativeFrame(
        positionUs: shown.value, width: Int64(pixels.width), height: Int64(pixels.height),
        rgba: FlutterStandardTypedData(bytes: pixels.rgba)))
  }
}
