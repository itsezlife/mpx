import AVFoundation
import CoreVideo
import ImageIO
import Metal
import VideoToolbox

/// The Apple side of a video's native chain: one compositor and one Metal pass
/// that `mpx_capture` exports edited videos with and `mpx_player` shows colour
/// changes with, so what plays is what is sent.

/// Why a frame, or what is drawn over it, could not be made.
public struct MpxVideoError: LocalizedError {
  public let message: String
  public var errorDescription: String? { message }

  init(_ message: String) { self.message = message }
}

/// A video track as far as drawing its frames needs it.
public struct MpxVideoTrack {
  let id: CMPersistentTrackID
  /// The stored frame, before the track's transform.
  public let naturalSize: CGSize
  public let transform: CGAffineTransform
  /// 0 when the container does not tell.
  public let frameRate: Float
  public let isHDR: Bool

  public init(
    id: CMPersistentTrackID, naturalSize: CGSize, transform: CGAffineTransform, frameRate: Float,
    isHDR: Bool
  ) {
    self.id = id
    self.naturalSize = naturalSize
    self.transform = transform
    self.frameRate = frameRate
    self.isHDR = isHDR
  }

  /// `track`, whose keys must be loaded.
  public init(_ track: AVAssetTrack) {
    self.init(
      id: track.trackID, naturalSize: track.naturalSize, transform: track.preferredTransform,
      frameRate: track.nominalFrameRate, isHDR: track.hasMediaCharacteristic(.containsHDRVideo))
  }

  /// The frame as shown.
  public var uprightSize: CGSize { CGSize(width: abs(turned.width), height: abs(turned.height)) }

  private var turned: CGRect { CGRect(origin: .zero, size: naturalSize).applying(transform) }

  /// Stored pixels to upright ones. A track's transform may leave the frame
  /// off the origin.
  fileprivate var toUpright: CGAffineTransform {
    transform.concatenating(CGAffineTransform(translationX: -turned.minX, y: -turned.minY))
  }
}

/// How output pixels find their colour. The upright frame and the stored one
/// are in fractions, so a decoded frame or an overlay of any resolution fits.
public struct MpxVideoFrameMap {
  /// Output pixel to a fraction of the upright source.
  fileprivate let outputToUpright: CGAffineTransform
  /// A fraction of the upright source to one of the stored frame.
  fileprivate let uprightToFrame: CGAffineTransform
  /// A pixel of the upright source to one of the output.
  let sourceToOutput: CGAffineTransform
  let uprightSize: CGSize
  /// Source pixels under one output pixel.
  fileprivate let pixelStep: CGFloat

  /// The map of `track`'s frames for an output whose pixels lie at
  /// `outputToUpright` in the upright frame's, `pixelStep` of them under each.
  /// Points are y down. By default the output is the upright frame itself.
  public init(
    of track: MpxVideoTrack, outputToUpright: CGAffineTransform = .identity,
    pixelStep: CGFloat = 1
  ) {
    let upright = track.uprightSize
    self.outputToUpright = outputToUpright.concatenating(
      CGAffineTransform(scaleX: 1 / upright.width, y: 1 / upright.height))
    uprightToFrame =
      CGAffineTransform(scaleX: upright.width, y: upright.height)
      .concatenating(track.toUpright.inverted())
      .concatenating(
        CGAffineTransform(
          scaleX: 1 / track.naturalSize.width, y: 1 / track.naturalSize.height))
    sourceToOutput = outputToUpright.inverted()
    uprightSize = upright
    self.pixelStep = pixelStep
  }
}

/// The colour changes of a video, ready to draw: the native form of the Dart
/// `VideoTone`, whose documentation is the format.
public struct MpxVideoTone {
  fileprivate static let count = 17
  private static let curveWidth = 256
  private static let curveRows = 2

  fileprivate let values: [Float]
  fileprivate let curves: MTLTexture?

  /// `values` are the packed doubles as the channel carries them. Fails when
  /// they or the table are not of the documented length, or there is no Metal
  /// device.
  public init(values: Data, curves: Data?) throws {
    guard values.count == Self.count * MemoryLayout<Double>.stride else {
      throw MpxVideoError("a tone of \(values.count) bytes")
    }
    // Copied: the channel's bytes need not be aligned for a double.
    var numbers = [Double](repeating: 0, count: Self.count)
    _ = numbers.withUnsafeMutableBytes { values.copyBytes(to: $0) }
    self.values = numbers.map { Float($0) }
    self.curves = try curves.map { table in
      let row = Self.curveWidth * 4
      guard table.count == row * Self.curveRows else {
        throw MpxVideoError("a table of curves of \(table.count) bytes")
      }
      let texture = try MpxVideoRenderer.shared.get().texture(
        width: Self.curveWidth, height: Self.curveRows)
      table.withUnsafeBytes { bytes in
        texture.replace(
          region: MTLRegionMake2D(0, 0, Self.curveWidth, Self.curveRows), mipmapLevel: 0,
          withBytes: bytes.baseAddress!, bytesPerRow: row)
      }
      return texture
    }
  }
}

/// What is drawn on every frame of one video.
public final class MpxVideoDrawing {
  fileprivate let map: MpxVideoFrameMap
  /// Premultiplied, over the whole upright frame.
  fileprivate let overlay: MTLTexture?
  fileprivate let moving: [MpxVideoMovingOverlay]
  /// As `overlay`, in front of what moves.
  fileprivate let above: MTLTexture?
  /// Where in the source what moves begins.
  private let start: CMTime

  private let lock = NSLock()
  private var current: MpxVideoTone?

  /// How the colours are changed; nil for not at all. Set from any thread
  /// while frames are drawn: each takes what is set when it starts.
  public var tone: MpxVideoTone? {
    get {
      lock.lock()
      defer { lock.unlock() }
      return current
    }
    set {
      lock.lock()
      current = newValue
      lock.unlock()
    }
  }

  private var broken: Error?

  /// What stopped a frame from being drawn, for whoever runs the video:
  /// AVFoundation tells of its own error only.
  public var failure: Error? {
    lock.lock()
    defer { lock.unlock() }
    return broken
  }

  fileprivate func fail(_ error: Error) {
    lock.lock()
    defer { lock.unlock() }
    if broken == nil { broken = error }
  }

  /// `overlay` is the path of an image that covers the upright frame, laid
  /// over the changed colours. `moving` lie over it, the last in front, and
  /// `above`, an image as `overlay` is, over them. What moves
  /// begins at `start` in the source.
  public init(
    map: MpxVideoFrameMap, tone: MpxVideoTone? = nil, overlay: String? = nil,
    moving: [MpxVideoMovingOverlay] = [], above: String? = nil, start: CMTime = .zero
  ) throws {
    self.map = map
    self.overlay = try overlay.map { try MpxVideoRenderer.shared.get().image(at: $0) }
    self.moving = moving
    self.above = try above.map { try MpxVideoRenderer.shared.get().image(at: $0) }
    self.start = start
    current = tone
  }

  /// What lies over the frame at `time` of the source after `overlay`, back
  /// to front.
  fileprivate func layers(at time: CMTime) throws -> [MpxVideoLayer] {
    guard !moving.isEmpty || above != nil else { return [] }
    let played = CMTimeConvertScale(
      time - start, timescale: 1_000_000, method: .roundHalfAwayFromZero)
    var layers = try moving.map { overlay in
      let frame = try overlay.frames.frame(at: max(0, played.value))
      return MpxVideoLayer(
        texture: frame.metal, owner: frame,
        place: MpxVideoLayerPlace(
          overlay.placement, over: map,
          pixels: CGSize(width: frame.metal.width, height: frame.metal.height)))
    }
    if let above {
      layers.append(
        MpxVideoLayer(
          texture: above, owner: nil,
          place: MpxVideoLayerPlace(
            .whole(of: map.uprightSize), over: map,
            pixels: CGSize(width: above.width, height: above.height))))
    }
    return layers
  }
}

/// Carries the drawing to the compositor, which AVFoundation creates itself.
final class MpxVideoInstruction: NSObject, AVVideoCompositionInstructionProtocol {
  // Longer than any video, so that no range of a reader falls outside it.
  let timeRange = CMTimeRange(
    start: .zero, duration: CMTime(value: 1_000_000, timescale: 1))
  let enablePostProcessing = false
  let containsTweening = true
  let requiredSourceTrackIDs: [NSValue]?
  let passthroughTrackID = kCMPersistentTrackID_Invalid
  let trackID: CMPersistentTrackID
  let drawing: MpxVideoDrawing

  init(trackID: CMPersistentTrackID, drawing: MpxVideoDrawing) {
    self.trackID = trackID
    self.drawing = drawing
    requiredSourceTrackIDs = [NSNumber(value: trackID)]
  }
}

/// Draws the frames of a video in one Metal pass.
///
/// A compositor of our own rather than Core Image's filter handler: it maps
/// pixel centres exactly and mixes colours as they are stored, as Flutter
/// does, so a video lands on what the editor showed.
public class MpxVideoCompositor: NSObject, AVVideoCompositing {
  /// The composition that draws `drawing` on every frame of `track`, at `size`
  /// in SDR, with no more than `maxFrameRate` frames a second.
  public static func composition(
    over track: MpxVideoTrack, drawing: MpxVideoDrawing, size: CGSize,
    maxFrameRate: Float = .infinity
  ) throws -> AVVideoComposition {
    // A device that cannot draw says so here, not on every frame.
    _ = try MpxVideoRenderer.shared.get()
    let composition = AVMutableVideoComposition()
    composition.renderSize = size
    if #available(iOS 16, *), track.isHDR {
      // It names the colours on the frames it returns: with colours named
      // here an HDR frame would come converted.
      composition.customVideoCompositorClass = MpxHDRVideoCompositor.self
    } else {
      composition.customVideoCompositorClass = MpxVideoCompositor.self
      composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
      composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
      composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
    }
    let known = track.frameRate > 0
    let rate = min(known ? track.frameRate : defaultFrameRate, maxFrameRate)
    let perSecond = CMTimeScale((rate * 1000).rounded())
    composition.frameDuration = CMTime(value: 1000, timescale: perSecond)
    // The source's own frame times, unless there are too many of them.
    if known, track.frameRate <= rate {
      composition.sourceTrackIDForFrameTiming = track.id
      // The beat is then for times without a frame, as before the first one.
      // Without an edit list that one lies whole frames past zero, and
      // AVFoundation does not hand it over at its very time, only after: a
      // beat a hair longer gets it, where an exact one is black once more.
      composition.frameDuration = CMTime(value: 1000, timescale: perSecond - 1)
    }
    composition.instructions = [MpxVideoInstruction(trackID: track.id, drawing: drawing)]
    return composition
  }

  /// When the frame of `track` that shows at `time` begins; `time` itself where
  /// the track has none there, or does not tell.
  @available(iOS 16.0, macOS 10.15, *)
  public static func frameTime(at time: CMTime, in track: AVAssetTrack) -> CMTime {
    // The samples have the file's times, which its edit list moves.
    guard
      let piece = track.segments.first(where: {
        !$0.isEmpty && $0.timeMapping.target.containsTime(time)
      })?.timeMapping,
      piece.source.duration == piece.target.duration
    else { return time }
    let moved = piece.source.start - piece.target.start
    guard let shown = track.makeSampleCursor(presentationTimeStamp: time + moved)?
      .presentationTimeStamp, shown.isNumeric
    else { return time }
    let begins = CMTimeMaximum(shown - moved, piece.target.start)
    return begins <= time ? begins : time
  }

  // Of a track that does not tell its own.
  private static let defaultFrameRate: Float = 30

  fileprivate static let bufferAttributes: [String: Any] = [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    kCVPixelBufferMetalCompatibilityKey as String: true,
    kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
  ]

  public var sourcePixelBufferAttributes: [String: Any]? { Self.bufferAttributes }
  public var requiredPixelBufferAttributesForRenderContext: [String: Any] { Self.bufferAttributes }

  private let lock = NSLock()
  private var lastFrame: (buffer: CVPixelBuffer, time: CMTime)?

  public func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

  public func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
    guard let instruction = request.videoCompositionInstruction as? MpxVideoInstruction,
      let output = request.renderContext.newPixelBuffer()
    else { return request.finish(with: MpxVideoError("no frame to draw into")) }
    let source = request.sourceFrame(byTrackID: instruction.trackID)
    guard let frame = held(source, at: request.compositionTime) else {
      // Sound may begin before the picture, and a track without an edit list
      // begins at its first frame's time, which reordering puts past zero.
      name(output)
      fillBlack(output)
      return request.finish(withComposedVideoFrame: output)
    }
    do {
      let frame = try standard(frame)
      name(output)
      try MpxVideoRenderer.shared.get().draw(
        frame, into: output, instruction.drawing, at: request.compositionTime
      ) { error in
        if let error {
          request.finish(with: error)
        } else {
          request.finish(withComposedVideoFrame: output)
        }
      }
    } catch {
      instruction.drawing.fail(error)
      request.finish(with: error)
    }
  }

  /// Names the colours of a frame to return, where the composition does not.
  func name(_ output: CVPixelBuffer) {}

  /// `frame` in SDR, as the renderer reads it.
  func standard(_ frame: CVPixelBuffer) throws -> CVPixelBuffer { frame }

  // What shows at `time`: `frame`, or the last one before where the source has
  // none (past the end of a track shorter than its sound). A player may have
  // come back from a later time, whose frame is not to be shown.
  private func held(_ frame: CVPixelBuffer?, at time: CMTime) -> CVPixelBuffer? {
    lock.lock()
    defer { lock.unlock() }
    if let frame { lastFrame = (frame, time) }
    guard let lastFrame, lastFrame.time <= time else { return nil }
    return lastFrame.buffer
  }

  private func fillBlack(_ output: CVPixelBuffer) {
    CVPixelBufferLockBaseAddress(output, [])
    defer { CVPixelBufferUnlockBaseAddress(output, []) }
    var black: UInt32 = 0xFF00_0000
    memset_pattern4(
      CVPixelBufferGetBaseAddress(output), &black, CVPixelBufferGetDataSize(output))
  }
}

/// Takes the frames of an HDR video as they are and brings them to SDR itself.
///
/// AVFoundation would do it for a composition that names SDR colours, but on
/// a Mac it hands over the first frame of a reader or a player unconverted and
/// named BT.709: a flash at the start of an export, a wrong picture while
/// paused. Before iOS 16 there is no conversion session, and it is left to
/// AVFoundation.
@available(iOS 16, *)
final class MpxHDRVideoCompositor: MpxVideoCompositor {
  private static let sourceAttributes: [String: Any] = [
    kCVPixelBufferPixelFormatTypeKey as String:
      kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,
    kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
  ]

  override var sourcePixelBufferAttributes: [String: Any]? { Self.sourceAttributes }
  @objc var supportsHDRSourceFrames: Bool { true }
  @objc var supportsWideColorSourceFrames: Bool { true }

  private let lock = NSLock()
  private var session: VTPixelTransferSession?
  private var pool: CVPixelBufferPool?
  private var poolSize = CGSize.zero

  override func name(_ output: CVPixelBuffer) {
    for (key, value) in [
      (kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2),
      (kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2),
      (kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2),
    ] { CVBufferSetAttachment(output, key, value, .shouldPropagate) }
  }

  override func standard(_ frame: CVPixelBuffer) throws -> CVPixelBuffer {
    lock.lock()
    defer { lock.unlock() }
    let session = try self.session ?? Self.makeSession()
    self.session = session
    let size = CGSize(
      width: CVPixelBufferGetWidth(frame), height: CVPixelBufferGetHeight(frame))
    if pool == nil || poolSize != size {
      var attributes = Self.bufferAttributes
      attributes[kCVPixelBufferWidthKey as String] = size.width
      attributes[kCVPixelBufferHeightKey as String] = size.height
      pool = nil
      CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
      poolSize = size
    }
    var result: CVPixelBuffer?
    if let pool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &result) }
    guard let result else { throw MpxVideoError("no memory for a frame in SDR") }
    let status = VTPixelTransferSessionTransferImage(session, from: frame, to: result)
    guard status == noErr else { throw MpxVideoError("no frame in SDR: \(status)") }
    return result
  }

  private static func makeSession() throws -> VTPixelTransferSession {
    var session: VTPixelTransferSession?
    VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session)
    guard let session else { throw MpxVideoError("no conversion to SDR") }
    for (key, value) in [
      (
        kVTPixelTransferPropertyKey_DestinationColorPrimaries,
        kCVImageBufferColorPrimaries_ITU_R_709_2
      ),
      (
        kVTPixelTransferPropertyKey_DestinationTransferFunction,
        kCVImageBufferTransferFunction_ITU_R_709_2
      ),
      (kVTPixelTransferPropertyKey_DestinationYCbCrMatrix, kCVImageBufferYCbCrMatrix_ITU_R_709_2),
    ] { VTSessionSetProperty(session, key: key, value: value) }
    return session
  }
}

/// The Metal side, one for the process: compiled when the first video
/// needs it.
final class MpxVideoRenderer {
  /// A failure stays: a device without Metal does not get one.
  static let shared = Result { try MpxVideoRenderer() }

  private let device: MTLDevice
  private let queue: MTLCommandQueue
  private let pipeline: MTLRenderPipelineState
  private let layerPipeline: MTLRenderPipelineState
  private let sampler: MTLSamplerState
  private let textures: CVMetalTextureCache
  // Bound where there is no overlay or no curves.
  private let nothing: MTLTexture

  private static let noTone = [Float](repeating: 0, count: MpxVideoTone.count)

  // The largest side every supported GPU takes.
  static let maxImageSide = 8192
  // Samples across one output pixel at most; past it a deep reduction
  // skips source pixels.
  private static let maxTaps: CGFloat = 16

  private init() throws {
    var cache: CVMetalTextureCache?
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
      CVMetalTextureCacheCreate(nil, nil, device, nil, &cache) == kCVReturnSuccess, let cache
    else { throw MpxVideoError("no Metal device") }
    // Compiled from source: a pod linked as a static library has no Metal
    // library of its own to load.
    let library = try device.makeLibrary(source: Self.shaders, options: nil)
    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = library.makeFunction(name: "mpx_core_video_vertex")
    descriptor.fragmentFunction = library.makeFunction(name: "mpx_core_video_fragment")
    descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
    let layer = MTLRenderPipelineDescriptor()
    layer.vertexFunction = library.makeFunction(name: "mpx_core_video_layer_vertex")
    layer.fragmentFunction = library.makeFunction(name: "mpx_core_video_layer_fragment")
    let target = layer.colorAttachments[0]!
    target.pixelFormat = .bgra8Unorm
    // The pictures are premultiplied.
    target.isBlendingEnabled = true
    target.sourceRGBBlendFactor = .one
    target.sourceAlphaBlendFactor = .one
    target.destinationRGBBlendFactor = .oneMinusSourceAlpha
    target.destinationAlphaBlendFactor = .oneMinusSourceAlpha
    let linear = MTLSamplerDescriptor()
    linear.minFilter = .linear
    linear.magFilter = .linear
    linear.sAddressMode = .clampToEdge
    linear.tAddressMode = .clampToEdge
    guard let sampler = device.makeSamplerState(descriptor: linear),
      let nothing = device.makeTexture(
        descriptor: .texture2DDescriptor(
          pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false))
    else { throw MpxVideoError("no Metal resources") }
    self.device = device
    self.queue = queue
    self.pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
    self.layerPipeline = try device.makeRenderPipelineState(descriptor: layer)
    self.sampler = sampler
    self.textures = cache
    self.nothing = nothing
  }

  /// An empty RGBA texture.
  func texture(width: Int, height: Int) throws -> MTLTexture {
    guard
      let texture = device.makeTexture(
        descriptor: .texture2DDescriptor(
          pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false))
    else { throw MpxVideoError("no memory for a \(width) x \(height) texture") }
    return texture
  }

  /// The image at `path` as a premultiplied sRGB texture, smaller than it is
  /// when no GPU would take it whole.
  func image(at path: String) throws -> MTLTexture {
    guard
      let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { throw MpxVideoError("cannot read an image to draw") }
    let scale = min(1, Double(Self.maxImageSide) / Double(max(image.width, image.height)))
    let width = max(1, Int(Double(image.width) * scale))
    let height = max(1, Int(Double(image.height) * scale))
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let pixels = context.data
    else { throw MpxVideoError("cannot decode an image to draw") }
    context.setBlendMode(.copy)
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    let texture = try texture(width: width, height: height)
    texture.replace(
      region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: pixels,
      bytesPerRow: context.bytesPerRow)
    return texture
  }

  /// Draws `frame`, the source's at `time`, into `output`; `done` is called on
  /// a Metal thread.
  func draw(
    _ frame: CVPixelBuffer, into output: CVPixelBuffer, _ drawing: MpxVideoDrawing,
    at time: CMTime, done: @escaping (Error?) -> Void
  ) throws {
    let source = try texture(over: frame)
    try draw(source.metal, owner: source.owner, into: output, drawing, at: time, done: done)
  }

  /// The same over a picture that is a texture already; `owner` lives until
  /// the pass has ended.
  func draw(
    _ picture: MTLTexture, owner: AnyObject?, into output: CVPixelBuffer,
    _ drawing: MpxVideoDrawing, at time: CMTime, done: @escaping (Error?) -> Void
  ) throws {
    let layers = try drawing.layers(at: time)
    let target = try texture(over: output)
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = target.metal
    pass.colorAttachments[0].loadAction = .dontCare
    pass.colorAttachments[0].storeAction = .store
    guard let commands = queue.makeCommandBuffer(),
      let encoder = commands.makeRenderCommandEncoder(descriptor: pass)
    else { throw MpxVideoError("no Metal commands") }

    let map = drawing.map
    let tone = drawing.tone
    let overlayStep =
      map.pixelStep * CGFloat(drawing.overlay?.width ?? 0) / map.uprightSize.width
    var values =
      Self.rows(map.outputToUpright) + Self.rows(map.uprightToFrame)
      + [
        Self.taps(map.pixelStep), drawing.overlay == nil ? 0 : Self.taps(overlayStep),
        tone == nil ? 0 : 1, tone?.curves == nil ? 0 : 1,
      ] + (tone?.values ?? Self.noTone)
    encoder.setRenderPipelineState(pipeline)
    encoder.setFragmentBytes(
      &values, length: values.count * MemoryLayout<Float>.stride, index: 0)
    encoder.setFragmentTexture(picture, index: 0)
    encoder.setFragmentTexture(drawing.overlay ?? nothing, index: 1)
    encoder.setFragmentTexture(tone?.curves ?? nothing, index: 2)
    encoder.setFragmentSamplerState(sampler, index: 0)
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    if !layers.isEmpty { encoder.setRenderPipelineState(layerPipeline) }
    let size = CGSize(
      width: CVPixelBufferGetWidth(output), height: CVPixelBufferGetHeight(output))
    for layer in layers {
      var corners = layer.place.corners(on: size)
      var numbers = [
        Float(layer.place.size.width), Float(layer.place.size.height),
        Self.taps(layer.place.reduction), 0,
        Float(layer.place.step.a), Float(layer.place.step.b),
        Float(layer.place.step.c), Float(layer.place.step.d),
      ]
      encoder.setVertexBytes(
        &corners, length: corners.count * MemoryLayout<SIMD4<Float>>.stride, index: 0)
      encoder.setFragmentBytes(
        &numbers, length: numbers.count * MemoryLayout<Float>.stride, index: 0)
      encoder.setFragmentTexture(layer.texture, index: 0)
      encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }
    encoder.endEncoding()

    for (key, value) in [
      (kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2),
      (kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2),
      (kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2),
    ] { CVBufferSetAttachment(output, key, value, .shouldPropagate) }

    commands.addCompletedHandler { commands in
      // The textures must outlive the pass.
      withExtendedLifetime((owner, target, layers)) {
        done(
          commands.status == .completed
            ? nil
            : MpxVideoError(
              "cannot draw a frame: \(commands.error?.localizedDescription ?? "unknown")"))
      }
    }
    commands.commit()
  }

  private func texture(over buffer: CVPixelBuffer) throws
    -> (metal: MTLTexture, owner: CVMetalTexture)
  {
    var made: CVMetalTexture?
    CVMetalTextureCacheCreateTextureFromImage(
      nil, textures, buffer, nil, .bgra8Unorm, CVPixelBufferGetWidth(buffer),
      CVPixelBufferGetHeight(buffer), 0, &made)
    guard let made, let texture = CVMetalTextureGetTexture(made) else {
      throw MpxVideoError("no texture over a frame")
    }
    return (texture, made)
  }

  // How many samples across an output pixel that covers `step` pixels: one
  // for each, so a reduction averages instead of skipping.
  static func taps(_ step: CGFloat) -> Float {
    Float(min(maxTaps, max(1, (step - 0.01).rounded(.up))))
  }

  // The two rows of a transform, each padded to a float4.
  private static func rows(_ map: CGAffineTransform) -> [Float] {
    [
      Float(map.a), Float(map.c), Float(map.tx), 0,
      Float(map.b), Float(map.d), Float(map.ty), 0,
    ]
  }

  private static let shaders = """
    #include <metal_stdlib>
    using namespace metal;

    struct Edit {
      float4 uprightX, uprightY;  // output pixel -> upright fraction
      float4 frameX, frameY;      // upright fraction -> stored frame fraction
      float2 taps;                // of the frame, of the overlay (0: none)
      float toned;                // whether the colours change
      float curved;               // whether there is a table of curves
      // MpxVideoTone's numbers, in their order.
      float shadows, highlights, contrast, fade, saturation;
      float shadowsRed, shadowsGreen, shadowsBlue, shadowsAmount;
      float lightsRed, lightsGreen, lightsBlue, lightsAmount;
      float exposure, warmth, grain, vignette;
    };

    struct Corner { float4 position [[position]]; };

    vertex Corner mpx_core_video_vertex(uint id [[vertex_id]]) {
      float2 corner = float2((id << 1) & 2, id & 2);
      return { float4(corner * 2.0 - 1.0, 0.0, 1.0) };
    }

    static float2 mapped(float4 x, float4 y, float2 point) {
      float3 p = float3(point, 1.0);
      return float2(dot(x.xyz, p), dot(y.xyz, p));
    }

    // The colour changes, tool by tool as in the formulas in Dart
    // (`ToneReference`): a change starts there, and the parity tests hold
    // this to it. Grain is for stills.

    static float3 curve(texture2d<float> table, sampler linear, float value, float row) {
      return table.sample(linear, float2((value * 255.0 + 0.5) / 256.0, row)).rgb;
    }

    static float3 curves(float3 c, texture2d<float> table, sampler linear) {
      float most = max3(c.r, c.g, c.b);
      float least = min3(c.r, c.g, c.b);
      float range = most - least;
      float light = (most + least) * 0.5;
      float lit = curve(table, linear, light, 0.75).r;
      float3 result = float3(lit);
      if (range > 0.0) {
        float full = light < 0.5 ? most + least : 2.0 - most - least;
        float saturation = range / full * smoothstep(0.0, 0.1, light)
            * (1.0 - smoothstep(0.8, 1.0, light));
        float reach = (lit < 0.5 ? lit : 1.0 - lit) * saturation;
        result = lit + reach * (2.0 * (c - least) / range - 1.0);
      }
      return float3(
          curve(table, linear, result.r, 0.25).r,
          curve(table, linear, result.g, 0.25).g,
          curve(table, linear, result.b, 0.25).b);
    }

    static float3 shadowsHighlights(float3 c, float shadows, float highlights) {
      float light = dot(c, float3(0.3));
      float dark = 1.0 - light;
      float lift = clamp(
          pow(light, 1.0 / shadows) - 0.76 * pow(light, 2.0 / shadows) - light, 0.0, 1.0);
      float lower = clamp(
          1.0 - pow(dark, 1.0 / (2.0 - highlights))
              + 0.8 * pow(dark, 2.0 / (2.0 - highlights)) - light,
          -1.0, 0.0);
      float scale = light > 0.0 ? (light + lift + lower) / light : 1.0;
      float steep = (light - 0.5) * 1.5 + 0.5;
      float white = steep * steep * steep * max(0.0, highlights - 1.0);
      float rest = 1.0 - steep;
      float black = rest * rest * rest * max(0.0, 1.0 - shadows);
      return mix(mix(c * scale, float3(1.0), white), float3(0.0), black);
    }

    static float3 raised(float3 c) {
      return -0.003671 * c * c * c + 0.3842 * c * c + 0.3764 * c + 0.2515;
    }

    static float3 warmed(float3 c, float warmth) {
      float light = dot(c, float3(0.299, 0.587, 0.114));
      float amount = 0.375 * warmth * sin(light * M_PI_F);
      float3 way = warmth > 0.0 ? float3(0.1765, -0.1255, 0.0902)
                                : float3(-0.0588, -0.1569, 0.1255);
      float luma = light + amount * way.x;
      float blue = (c.b - light) / 1.772 + amount * way.y;
      float red = (c.r - light) / 1.402 + amount * way.z;
      return saturate(float3(
          luma + 1.402 * red,
          luma - 0.299 * 1.402 / 0.587 * red - 0.114 * 1.772 / 0.587 * blue,
          luma + 1.772 * blue));
    }

    static float3 vignetted(float3 c, float2 place, float vignette) {
      float far = length(place - 0.5) * M_SQRT2_F * 0.7;
      const float power = 1.0 / (1.0 - 0.62);
      float curve = far > 0.5 ? 1.0 - pow(max(0.0, 2.0 - 2.0 * far), power) * 0.5
                              : pow(2.0 * far, power) * 0.5;
      float amount = curve * vignette * 0.645;
      return pow(c, float3(1.0 / (1.0 - amount))) * (1.0 - amount * amount);
    }

    // `c` at `place`, a fraction of the upright frame.
    static float3 toned(
        float3 c, float2 place, constant Edit &edit, texture2d<float> table, sampler linear) {
      if (edit.curved > 0.5) c = curves(c, table, linear);
      if (edit.shadows != 1.0 || edit.highlights != 1.0) {
        c = shadowsHighlights(c, edit.shadows, edit.highlights);
      }
      c = saturate((c - 0.5) * edit.contrast + 0.5);
      c += (-0.9772 * c * c * c + 1.708 * c * c - 1.0603 * c + 0.2878) * edit.fade;
      c = saturate(mix(float3(dot(c, float3(0.2126, 0.7152, 0.0722))), c, edit.saturation));
      if (edit.shadowsAmount > 0.0) {
        float3 tint = float3(edit.shadowsRed, edit.shadowsGreen, edit.shadowsBlue);
        c = saturate(mix(c, mix(c, raised(c), tint), edit.shadowsAmount));
      }
      if (edit.lightsAmount > 0.0) {
        float3 tint = float3(edit.lightsRed, edit.lightsGreen, edit.lightsBlue);
        c = saturate(mix(c, mix(c, 1.0 - raised(1.0 - c), 1.0 - tint), edit.lightsAmount));
      }
      if (edit.exposure != 0.0) {
        float strength = 1.0 + abs(edit.exposure) * 1.045;
        c = 1.0 - pow(1.0 - c, float3(edit.exposure > 0.0 ? strength : 1.0 / strength));
      }
      if (edit.warmth != 0.0) c = warmed(c, edit.warmth);
      if (edit.vignette > 0.0) c = vignetted(c, place, edit.vignette);
      return saturate(c);
    }

    // Where in the output pixel at `center` one of its samples lies.
    static float2 sampled(float2 center, int column, int row, int taps) {
      return center - 0.5 + (float2(column, row) + 0.5) / float(taps);
    }

    fragment float4 mpx_core_video_fragment(
        Corner in [[stage_in]],
        constant Edit &edit [[buffer(0)]],
        texture2d<float> frame [[texture(0)]],
        texture2d<float> overlay [[texture(1)]],
        texture2d<float> table [[texture(2)]],
        sampler linear [[sampler(0)]]) {
      float2 center = in.position.xy;
      // Both means are over the output pixel; the colours change before the
      // mean is taken, as they do before the picture is scaled.
      int taps = int(edit.taps.x);
      float3 color = float3(0.0);
      for (int row = 0; row < taps; row++) {
        for (int column = 0; column < taps; column++) {
          float2 place = mapped(
              edit.uprightX, edit.uprightY, sampled(center, column, row, taps));
          float3 c = frame.sample(linear, mapped(edit.frameX, edit.frameY, place)).rgb;
          color += edit.toned > 0.5 ? toned(c, place, edit, table, linear) : c;
        }
      }
      color /= float(taps * taps);
      taps = int(edit.taps.y);
      if (taps > 0) {
        float4 over = float4(0.0);
        for (int row = 0; row < taps; row++) {
          for (int column = 0; column < taps; column++) {
            over += overlay.sample(
                linear,
                mapped(edit.uprightX, edit.uprightY, sampled(center, column, row, taps)));
          }
        }
        over /= float(taps * taps);
        color = over.rgb + color * (1.0 - over.a);  // premultiplied
      }
      return float4(color, 1.0);
    }

    // A premultiplied picture under any turn and scale, blended over the frame
    // (`MpxVideoLayerPlace`).
    struct Layer {
      float2 size;  // as drawn, in output pixels
      float taps;
      float unused;
      float4 step;  // over one output pixel, right (xy) and down (zw)
    };

    struct LayerPoint {
      float4 position [[position]];
      float2 place;
    };

    vertex LayerPoint mpx_core_video_layer_vertex(
        uint id [[vertex_id]], constant float4 *corners [[buffer(0)]]) {
      return { float4(corners[id].xy, 0.0, 1.0), corners[id].zw };
    }

    fragment float4 mpx_core_video_layer_fragment(
        LayerPoint in [[stage_in]],
        constant Layer &layer [[buffer(0)]],
        texture2d<float> picture [[texture(0)]],
        sampler linear [[sampler(0)]]) {
      int taps = int(layer.taps);
      float4 sum = float4(0.0);
      for (int row = 0; row < taps; row++) {
        for (int column = 0; column < taps; column++) {
          float2 at = sampled(float2(0.0), column, row, taps);
          sum += picture.sample(
              linear, in.place + at.x * layer.step.xy + at.y * layer.step.zw);
        }
      }
      // The part of the pixel the picture covers, so a turned edge is smooth.
      float2 inside = min(in.place, 1.0 - in.place) * layer.size;
      float2 covered = saturate(inside + 0.5);
      return sum / float(taps * taps) * covered.x * covered.y;
    }
    """
}
