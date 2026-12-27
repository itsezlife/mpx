// What the tests in Dart run of the Swift side, on a Mac, without an app:
// `test/support/swift_checks.dart` compiles it together with Classes.
import AVFoundation
import Foundation

struct Failed: Error { let message: String }

func expect(_ holds: Bool, _ message: @autoclosure () -> String) throws {
  if !holds { throw Failed(message: message()) }
}

/// What there is to see and to hear in one of the test clips, in seconds: grey
/// with a flash, and a beep in the silence.
struct Marks: CustomStringConvertible {
  /// The first frame that is not black.
  var picture = Double.infinity
  var flash = Double.infinity
  var beep = Double.infinity
  var black: [Double] = []
  var first = Double.infinity
  var last = 0.0

  var description: String {
    "first \(first), picture \(picture), flash \(flash), beep \(beep), black \(black)"
  }

  /// Times count from `start`.
  init(of url: URL, start: CMTime = .zero) throws {
    let asset = AVURLAsset(url: url)
    let reader = try AVAssetReader(asset: asset)
    reader.timeRange = CMTimeRange(start: start, end: .positiveInfinity)
    let video = AVAssetReaderTrackOutput(
      track: asset.tracks(withMediaType: .video)[0],
      outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    let audio = AVAssetReaderAudioMixOutput(
      audioTracks: asset.tracks(withMediaType: .audio),
      audioSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
      ])
    reader.add(video)
    reader.add(audio)
    reader.startReading()
    while let sample = video.copyNextSampleBuffer() {
      guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
      let time = (CMSampleBufferGetPresentationTimeStamp(sample) - start).seconds
      let bright = Self.brightness(of: buffer)
      first = min(first, time)
      last = max(last, time)
      if bright < 20 { black.append(time) } else { picture = min(picture, time) }
      if bright > 180 { flash = min(flash, time) }
    }
    while let sample = audio.copyNextSampleBuffer() {
      guard beep == .infinity, let block = CMSampleBufferGetDataBuffer(sample) else { continue }
      var values = [Int16](repeating: 0, count: CMBlockBufferGetDataLength(block) / 2)
      CMBlockBufferCopyDataBytes(
        block, atOffset: 0, dataLength: values.count * 2, destination: &values)
      if let index = values.firstIndex(where: { abs(Int($0)) > 8000 }) {
        beep =
          (CMSampleBufferGetPresentationTimeStamp(sample) - start).seconds
          + Double(index) / 44_100
      }
    }
    try expect(reader.status == .completed, "not read: \(String(describing: reader.error))")
  }

  private static func brightness(of buffer: CVPixelBuffer) -> Int {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    let rows = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
    let y = CVPixelBufferGetHeight(buffer) / 2, x = CVPixelBufferGetWidth(buffer) / 2
    return Int(rows[y * CVPixelBufferGetBytesPerRow(buffer) + x * 4 + 1])
  }
}

/// Exports `source` from `start` to `end` in microseconds, held to a rate.
func export(_ source: URL, to output: URL, start: Int, end: Int, frameRate: Double) throws {
  let transcoder = CaptureTranscoder()
  var outcome: [String: Any]?
  transcoder.emit = { event in
    DispatchQueue.main.async { if event["type"] as? String != "progress" { outcome = event } }
  }
  try transcoder.enqueue(
    CompressionRequest([
      "job": 1, "source": source.path, "output": output.path, "width": 320, "height": 180,
      "videoBitrate": 300_000, "audioBitrate": 64_000, "audioChannels": 1, "edited": true,
      "startUs": start, "endUs": end, "durationUs": end - start, "frameRate": frameRate,
    ]))
  let limit = Date().addingTimeInterval(30)
  while outcome == nil, Date() < limit {
    RunLoop.main.run(until: Date().addingTimeInterval(0.01))
  }
  try expect(
    outcome?["type"] as? String == "done", "no export: \(String(describing: outcome))")
}

/// Sound and picture of the export lie as they do in the source, and black
/// stands only where that has no picture yet.
func late(_ arguments: [String]) throws {
  let source = URL(fileURLWithPath: arguments[0])
  let output = URL(fileURLWithPath: arguments[1])
  let start = Int(arguments[2])!, end = Int(arguments[3])!, rate = Double(arguments[4])!
  try export(source, to: output, start: start, end: end, frameRate: rate)
  let before = try Marks(of: source), after = try Marks(of: output)
  // Where a file does not tell how much of its AAC is the encoder's lead,
  // AVFoundation guesses, and by where it starts to read not the same: up to
  // 48 ms apart. The export has what any reader of that range is given.
  let heard = try Marks(of: source, start: CMTime(value: Int64(start), timescale: 1_000_000)).beep
  let from = Double(start) / 1_000_000
  // A thinned out picture may come a beat later.
  let beat = rate < 30 ? 1 / rate : 0
  let told = "source: \(before); output from \(from): \(after)"
  if CommandLine.arguments.contains("--tell") { print(told) }
  try expect(before.picture > 0.04, "the source is not late: \(told)")
  try expect(abs(after.beep - heard) < 0.005, "the sound moved from \(heard). \(told)")
  let apart = (after.flash - after.beep) - (before.flash - before.beep)
  try expect(abs(apart) < 0.05 + beat, "sound and picture are \(apart) apart. \(told)")
  let flash = after.flash - (before.flash - from)
  try expect(flash > -0.005 && flash < beat + 0.005, "the picture moved. \(told)")
  try expect(after.first < 0.005, "does not begin at 0. \(told)")
  let picture = after.picture - max(0, before.picture - from)
  try expect(picture > -0.005 && picture < beat + 0.005, "black too long or short. \(told)")
  try expect(after.black.allSatisfy { $0 < after.picture }, "black later on. \(told)")
}

/// The files under `folder` that this process has open.
func opened(under folder: String) -> [String] {
  (0..<getdtablesize()).compactMap { descriptor in
    var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
    guard fcntl(descriptor, F_GETPATH, &path) != -1 else { return nil }
    let name = String(cString: path)
    return name.contains(folder) ? name : nil
  }
}

/// What an export wrote with is let go of when it is done: a writer that stays
/// holds its file and an encoder of the device, and the next ones are slower.
func released(_ arguments: [String]) throws {
  let source = URL(fileURLWithPath: arguments[0])
  let folder = URL(fileURLWithPath: arguments[1])
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  for index in 0..<3 {
    let output = folder.appendingPathComponent("\(index).mp4")
    try export(source, to: output, start: 0, end: 1_000_000, frameRate: 30)
  }
  let limit = Date().addingTimeInterval(3)
  while !opened(under: folder.lastPathComponent).isEmpty, Date() < limit {
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
  }
  let left = opened(under: folder.lastPathComponent)
  try expect(left.isEmpty, "still open: \(left)")
}

do {
  let arguments = Array(CommandLine.arguments.dropFirst())
  switch arguments.first {
  case "late": try late(Array(arguments.dropFirst()))
  case "released": try released(Array(arguments.dropFirst()))
  case "round asks": try RoundFactsChecks.asks()
  case "round cameras": try RoundFactsChecks.cameras()
  case "round mixes": try RoundPicturesChecks.mixes()
  case "round covers": try RoundPicturesChecks.covers()
  case "microphone opens": try MicrophoneChecks().opens()
  case "microphone closes": try MicrophoneChecks().closes()
  case "microphone lost": try MicrophoneChecks().isLost()
  case "microphone refused": try MicrophoneChecks().isRefused()
  case "microphone never heard": try MicrophoneChecks().neverHeard()
  case "microphone rates": try MicrophoneChecks().converts()
  case "microphone ring": try MicrophoneChecks().ring()
  case "microphone silent": try MicrophoneChecks().silent()
  default: throw Failed(message: "unknown: \(arguments)")
  }
} catch {
  // Told apart from a crash by the code.
  print((error as? Failed)?.message ?? "refused: \(error)")
  exit(error is Failed ? 1 : 3)
}
