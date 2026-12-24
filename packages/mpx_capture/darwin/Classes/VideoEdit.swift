import AVFoundation

/// A video track as far as drawing its frames needs it.
struct VideoTrackShape {
  let id: CMPersistentTrackID
  /// The stored frame, before the track's transform.
  let naturalSize: CGSize
  let transform: CGAffineTransform
  /// 0 when the container does not tell.
  let frameRate: Float
}

/// The edit keys of the transcode plan (the format is with the Dart
/// `TranscodePlanEncoder`).
struct VideoEdit {
  /// What is kept of the upright frame and how it is turned, in its pixels.
  struct Geometry {
    let center: CGPoint
    let size: CGSize
    /// Radians, clockwise.
    let angle: CGFloat
    let quarterTurns: Int
    let mirrored: Bool
  }

  let timeRange: CMTimeRange?
  let muted: Bool
  let overlay: String?
  let geometry: Geometry?
  let maxFrameRate: Float?

  /// The edit in `args`, or nil when the plan has none.
  init?(_ args: [String: Any]) throws {
    guard args["edited"] as? Bool == true else { return nil }
    func number(_ key: String) -> Double? { (args[key] as? NSNumber)?.doubleValue }

    if let start = args["startUs"] as? NSNumber, let end = args["endUs"] as? NSNumber {
      timeRange = CMTimeRange(
        start: CMTime(value: start.int64Value, timescale: 1_000_000),
        end: CMTime(value: end.int64Value, timescale: 1_000_000))
    } else {
      timeRange = nil
    }
    muted = args["muted"] as? Bool ?? false
    overlay = args["overlay"] as? String
    maxFrameRate = number("frameRate").map { Float($0) }
    if let x = number("cropCenterX") {
      guard let y = number("cropCenterY"), let width = number("cropWidth"),
        let height = number("cropHeight"), let angle = number("cropAngle"),
        let quarterTurns = args["quarterTurns"] as? Int,
        let mirrored = args["mirrored"] as? Bool
      else { throw CaptureError.failed("compress: incomplete geometry") }
      geometry = Geometry(
        center: CGPoint(x: x, y: y), size: CGSize(width: width, height: height),
        angle: angle * .pi / 180, quarterTurns: quarterTurns, mirrored: mirrored)
    } else {
      geometry = nil
    }
  }

  /// What the encoder writes about the drawn frames.
  static let outputColor: [String: Any] = [
    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
  ]

  /// Frames a second of the output: the track's own, held to the plan's.
  func frameRate(of track: VideoTrackShape) -> Float {
    let limit = maxFrameRate ?? 30
    return track.frameRate > 0 ? min(track.frameRate, limit) : limit
  }

  /// The composition that draws every frame of `track` edited, at
  /// `width` by `height`, in SDR.
  func composition(over track: VideoTrackShape, width: Int, height: Int) throws
    -> AVVideoComposition
  {
    let renderer = try VideoFrameRenderer.shared.get()
    let output = CGSize(width: width, height: height)
    let drawing = VideoFrameDrawing(
      map: frameMap(of: track, output: output),
      overlay: try overlay.map { try renderer.overlayTexture(path: $0) })

    let composition = AVMutableVideoComposition()
    composition.customVideoCompositorClass = VideoEditCompositor.self
    composition.renderSize = output
    // An HDR frame reaches the compositor already tone-mapped to these: it
    // does not say it takes HDR or wide colour.
    composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
    composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
    composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
    let rate = frameRate(of: track)
    composition.frameDuration = CMTime(
      value: 1000, timescale: CMTimeScale((rate * 1000).rounded()))
    // The source's own frame times, unless there are too many of them.
    if track.frameRate > 0, track.frameRate <= rate {
      composition.sourceTrackIDForFrameTiming = track.id
    }
    composition.instructions = [VideoEditInstruction(trackID: track.id, drawing: drawing)]
    return composition
  }

  /// Where in the source each output pixel is read. Points are y down, as
  /// they are in the plan and in a track's transform.
  private func frameMap(of track: VideoTrackShape, output: CGSize) -> VideoFrameMap {
    let turned = CGRect(origin: .zero, size: track.naturalSize).applying(track.transform)
    let upright = CGSize(width: abs(turned.width), height: abs(turned.height))
    // A track's transform may leave the frame off the origin.
    let toUpright = track.transform.concatenating(
      CGAffineTransform(translationX: -turned.minX, y: -turned.minY))

    let geometry =
      self.geometry
      ?? Geometry(
        center: CGPoint(x: upright.width / 2, y: upright.height / 2), size: upright,
        angle: 0, quarterTurns: 0, mirrored: false)
    let kept = geometry.size
    let shown =
      geometry.quarterTurns % 2 == 0
      ? kept : CGSize(width: kept.height, height: kept.width)
    // The plan's order backwards: scale, quarter turns, mirror, cut, angle.
    var toSource = CGAffineTransform(
      scaleX: shown.width / output.width, y: shown.height / output.height)
    toSource = toSource.concatenating(
      CGAffineTransform(translationX: -shown.width / 2, y: -shown.height / 2))
    toSource = toSource.concatenating(
      CGAffineTransform(rotationAngle: -CGFloat(geometry.quarterTurns) * .pi / 2))
    if geometry.mirrored {
      toSource = toSource.concatenating(CGAffineTransform(scaleX: -1, y: 1))
    }
    toSource = toSource.concatenating(CGAffineTransform(rotationAngle: -geometry.angle))
    toSource = toSource.concatenating(
      CGAffineTransform(translationX: geometry.center.x, y: geometry.center.y))

    return VideoFrameMap(
      outputToOverlay: toSource.concatenating(
        CGAffineTransform(scaleX: 1 / upright.width, y: 1 / upright.height)),
      overlayToFrame:
        CGAffineTransform(scaleX: upright.width, y: upright.height)
        .concatenating(toUpright.inverted())
        .concatenating(
          CGAffineTransform(
            scaleX: 1 / track.naturalSize.width, y: 1 / track.naturalSize.height)),
      pixelStep: max(shown.width / output.width, shown.height / output.height),
      uprightWidth: upright.width)
  }
}
