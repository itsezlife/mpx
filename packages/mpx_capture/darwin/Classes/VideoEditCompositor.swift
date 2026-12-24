import AVFoundation
import CoreVideo
import ImageIO
import Metal

/// How output pixels find their colour. Both ends are fractions of the
/// picture, so a decoded frame or an overlay of any resolution fits.
struct VideoFrameMap {
  /// Output pixel to a fraction of the upright source.
  let outputToOverlay: CGAffineTransform
  /// A fraction of the upright source to one of the stored frame.
  let overlayToFrame: CGAffineTransform
  /// Source pixels under one output pixel.
  let pixelStep: CGFloat
  let uprightWidth: CGFloat
}

/// What one export draws on every frame.
final class VideoFrameDrawing {
  let map: VideoFrameMap
  /// Premultiplied, over the whole upright frame.
  let overlay: MTLTexture?

  init(map: VideoFrameMap, overlay: MTLTexture?) {
    self.map = map
    self.overlay = overlay
  }
}

/// Carries the drawing to the compositor, which AVFoundation creates itself.
final class VideoEditInstruction: NSObject, AVVideoCompositionInstructionProtocol {
  // Longer than any video, so that no range of a reader falls outside it.
  let timeRange = CMTimeRange(
    start: .zero, duration: CMTime(value: 1_000_000, timescale: 1))
  let enablePostProcessing = false
  let containsTweening = true
  let requiredSourceTrackIDs: [NSValue]?
  let passthroughTrackID = kCMPersistentTrackID_Invalid
  let trackID: CMPersistentTrackID
  let drawing: VideoFrameDrawing

  init(trackID: CMPersistentTrackID, drawing: VideoFrameDrawing) {
    self.trackID = trackID
    self.drawing = drawing
    requiredSourceTrackIDs = [NSNumber(value: trackID)]
  }
}

/// Draws the frames of an edited video in one Metal pass.
///
/// A compositor of our own rather than Core Image's filter handler: it maps
/// pixel centres exactly and mixes colours as they are stored, as Flutter
/// does, so the export lands on what the editor showed.
final class VideoEditCompositor: NSObject, AVVideoCompositing {
  private static let bufferAttributes: [String: Any] = [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    kCVPixelBufferMetalCompatibilityKey as String: true,
    kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
  ]

  var sourcePixelBufferAttributes: [String: Any]? { Self.bufferAttributes }
  var requiredPixelBufferAttributesForRenderContext: [String: Any] { Self.bufferAttributes }

  private let lock = NSLock()
  private var lastFrame: CVPixelBuffer?

  func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

  func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
    guard let instruction = request.videoCompositionInstruction as? VideoEditInstruction,
      let output = request.renderContext.newPixelBuffer()
    else { return request.finish(with: CaptureError.failed("no frame to draw into")) }
    // Past the last frame of a track shorter than its sound: it stays.
    guard let frame = held(request.sourceFrame(byTrackID: instruction.trackID)) else {
      return request.finish(with: CaptureError.failed("no source frame"))
    }
    do {
      try VideoFrameRenderer.shared.get().draw(frame, into: output, instruction.drawing) {
        error in
        if let error {
          request.finish(with: error)
        } else {
          request.finish(withComposedVideoFrame: output)
        }
      }
    } catch {
      request.finish(with: error)
    }
  }

  private func held(_ frame: CVPixelBuffer?) -> CVPixelBuffer? {
    lock.lock()
    defer { lock.unlock() }
    if let frame { lastFrame = frame }
    return lastFrame
  }
}

/// The Metal side, one for the process: compiled on the first edited export.
final class VideoFrameRenderer {
  /// A failure stays: a device without Metal does not get one.
  static let shared = Result { try VideoFrameRenderer() }

  private let device: MTLDevice
  private let queue: MTLCommandQueue
  private let pipeline: MTLRenderPipelineState
  private let sampler: MTLSamplerState
  private let textures: CVMetalTextureCache
  private let noOverlay: MTLTexture

  // The largest side every supported GPU takes.
  private static let maxOverlaySide = 8192
  // Samples across one output pixel at most; past it a deep reduction
  // skips source pixels.
  private static let maxTaps: CGFloat = 16

  private init() throws {
    var cache: CVMetalTextureCache?
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
      CVMetalTextureCacheCreate(nil, nil, device, nil, &cache) == kCVReturnSuccess, let cache
    else { throw CaptureError.failed("no Metal device") }
    // Compiled from source: a pod linked as a static library has no Metal
    // library of its own to load.
    let library = try device.makeLibrary(source: Self.shaders, options: nil)
    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = library.makeFunction(name: "mpx_capture_edit_vertex")
    descriptor.fragmentFunction = library.makeFunction(name: "mpx_capture_edit_fragment")
    descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
    let linear = MTLSamplerDescriptor()
    linear.minFilter = .linear
    linear.magFilter = .linear
    linear.sAddressMode = .clampToEdge
    linear.tAddressMode = .clampToEdge
    guard let sampler = device.makeSamplerState(descriptor: linear),
      let noOverlay = device.makeTexture(
        descriptor: .texture2DDescriptor(
          pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false))
    else { throw CaptureError.failed("no Metal resources") }
    self.device = device
    self.queue = queue
    self.pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
    self.sampler = sampler
    self.textures = cache
    self.noOverlay = noOverlay
  }

  /// The image at `path` as a premultiplied sRGB texture.
  func overlayTexture(path: String) throws -> MTLTexture {
    guard
      let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { throw CaptureError.failed("cannot read the overlay") }
    let scale = min(1, Double(Self.maxOverlaySide) / Double(max(image.width, image.height)))
    let width = max(1, Int(Double(image.width) * scale))
    let height = max(1, Int(Double(image.height) * scale))
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let pixels = context.data
    else { throw CaptureError.failed("cannot decode the overlay") }
    context.setBlendMode(.copy)
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard
      let texture = device.makeTexture(
        descriptor: .texture2DDescriptor(
          pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false))
    else { throw CaptureError.failed("no memory for the overlay") }
    texture.replace(
      region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: pixels,
      bytesPerRow: context.bytesPerRow)
    return texture
  }

  /// Draws `frame` into `output`; `done` is called on a Metal thread.
  func draw(
    _ frame: CVPixelBuffer, into output: CVPixelBuffer, _ drawing: VideoFrameDrawing,
    done: @escaping (Error?) -> Void
  ) throws {
    let source = try texture(over: frame)
    let target = try texture(over: output)
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = target.metal
    pass.colorAttachments[0].loadAction = .dontCare
    pass.colorAttachments[0].storeAction = .store
    guard let commands = queue.makeCommandBuffer(),
      let encoder = commands.makeRenderCommandEncoder(descriptor: pass)
    else { throw CaptureError.failed("no Metal commands") }

    let map = drawing.map
    let overlayStep =
      map.pixelStep * CGFloat(drawing.overlay?.width ?? 0) / map.uprightWidth
    var values =
      Self.rows(map.outputToOverlay) + Self.rows(map.overlayToFrame)
      + [Self.taps(map.pixelStep), drawing.overlay == nil ? 0 : Self.taps(overlayStep), 0, 0]
    encoder.setRenderPipelineState(pipeline)
    encoder.setFragmentBytes(
      &values, length: values.count * MemoryLayout<Float>.stride, index: 0)
    encoder.setFragmentTexture(source.metal, index: 0)
    encoder.setFragmentTexture(drawing.overlay ?? noOverlay, index: 1)
    encoder.setFragmentSamplerState(sampler, index: 0)
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    encoder.endEncoding()

    for (key, value) in [
      (kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2),
      (kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2),
      (kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2),
    ] { CVBufferSetAttachment(output, key, value, .shouldPropagate) }

    commands.addCompletedHandler { commands in
      // The textures must outlive the pass.
      withExtendedLifetime((source, target)) {
        done(
          commands.status == .completed
            ? nil
            : CaptureError.failed(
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
      throw CaptureError.failed("no texture over a frame")
    }
    return (texture, made)
  }

  // How many samples across an output pixel that covers `step` pixels: one
  // for each, so a reduction averages instead of skipping.
  private static func taps(_ step: CGFloat) -> Float {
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
      float4 overlayX, overlayY;  // output pixel -> upright fraction
      float4 frameX, frameY;      // upright fraction -> stored frame fraction
      float4 taps;                // of the frame, of the overlay (0: none)
    };

    struct Corner { float4 position [[position]]; };

    vertex Corner mpx_capture_edit_vertex(uint id [[vertex_id]]) {
      float2 corner = float2((id << 1) & 2, id & 2);
      return { float4(corner * 2.0 - 1.0, 0.0, 1.0) };
    }

    static float2 mapped(float4 x, float4 y, float2 point) {
      float3 p = float3(point, 1.0);
      return float2(dot(x.xyz, p), dot(y.xyz, p));
    }

    // The mean of the texture under the output pixel at `center`.
    static float4 covered(
        texture2d<float> picture, sampler linear, float2 center, int taps,
        constant Edit &edit, bool stored) {
      float4 sum = float4(0.0);
      for (int row = 0; row < taps; row++) {
        for (int column = 0; column < taps; column++) {
          float2 at = center - 0.5 + (float2(column, row) + 0.5) / float(taps);
          float2 place = mapped(edit.overlayX, edit.overlayY, at);
          if (stored) place = mapped(edit.frameX, edit.frameY, place);
          sum += picture.sample(linear, place);
        }
      }
      return sum / float(taps * taps);
    }

    fragment float4 mpx_capture_edit_fragment(
        Corner in [[stage_in]],
        constant Edit &edit [[buffer(0)]],
        texture2d<float> frame [[texture(0)]],
        texture2d<float> overlay [[texture(1)]],
        sampler linear [[sampler(0)]]) {
      float2 center = in.position.xy;
      float3 color =
          covered(frame, linear, center, int(edit.taps.x), edit, true).rgb;
      if (edit.taps.y > 0.5) {
        float4 over =
            covered(overlay, linear, center, int(edit.taps.y), edit, false);
        color = over.rgb + color * (1.0 - over.a);  // premultiplied
      }
      return float4(color, 1.0);
    }
    """
}
