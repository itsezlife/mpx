import AVFoundation
import Foundation
import mpx_core

#if os(iOS)
  import Flutter
#elseif os(macOS)
  import FlutterMacOS
#endif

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

  /// A frame loop and where it lies in the upright frame.
  struct Moving {
    let path: String
    let placement: MpxVideoPlacement
  }

  let timeRange: CMTimeRange?
  let muted: Bool
  let tone: MpxVideoTone?
  let overlay: String?
  /// What moves over that, the lowest first.
  let moving: [Moving]
  /// How long those have played in the first frame of the output.
  let movingOffset: CMTime
  /// Path of the image over those.
  let overlayAbove: String?
  /// Path of a photo that is every frame, in place of a source video.
  let picture: String?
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
    if let values = args["tone"] as? FlutterStandardTypedData {
      let curves = args["toneCurves"] as? FlutterStandardTypedData
      tone = try MpxVideoTone(values: values.data, curves: curves?.data)
    } else {
      tone = nil
    }
    overlay = args["overlay"] as? String
    moving = try (args["moving"] as? [[String: Any]] ?? []).map(Self.moving)
    movingOffset = CMTime(
      value: (args["movingOffsetUs"] as? NSNumber)?.int64Value ?? 0, timescale: 1_000_000)
    overlayAbove = args["overlayAbove"] as? String
    picture = args["picture"] as? String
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

  private static func moving(_ args: [String: Any]) throws -> Moving {
    func number(_ key: String) throws -> Double {
      guard let value = args[key] as? NSNumber else {
        throw CaptureError.failed("compress: missing \(key) of what moves")
      }
      return value.doubleValue
    }
    guard let path = args["path"] as? String, let mirrored = args["mirrored"] as? Bool
    else { throw CaptureError.failed("compress: incomplete moving") }
    return Moving(
      path: path,
      placement: MpxVideoPlacement(
        center: CGPoint(x: try number("centerX"), y: try number("centerY")),
        size: CGSize(width: try number("width"), height: try number("height")),
        angle: try number("angle") * .pi / 180, mirrored: mirrored))
  }

  /// What the encoder writes about the drawn frames.
  static let outputColor: [String: Any] = [
    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
  ]

  /// Frames a second of the output: the track's own, held to the plan's.
  func frameRate(of track: MpxVideoTrack) -> Float {
    let limit = maxFrameRate ?? 30
    return track.frameRate > 0 ? min(track.frameRate, limit) : limit
  }

  /// What makes a frame of `track` one of an `output` of that size. Reads the
  /// files of the edit.
  func drawing(on track: MpxVideoTrack, output: CGSize) throws -> MpxVideoDrawing {
    for path in [overlay, overlayAbove].compactMap({ $0 }) + moving.map({ $0.path })
    where !FileManager.default.fileExists(atPath: path) {
      throw CaptureError.missingFile
    }
    return try MpxVideoDrawing(
      map: frameMap(of: track, output: output), tone: tone, overlay: overlay,
      moving: moving.map {
        try MpxVideoMovingOverlay(path: $0.path, placement: $0.placement)
      },
      above: overlayAbove, start: (timeRange?.start ?? .zero) - movingOffset)
  }

  /// The composition that draws `drawing` on every frame of `track`, in SDR.
  func composition(over track: MpxVideoTrack, _ drawing: MpxVideoDrawing, output: CGSize) throws
    -> AVVideoComposition
  {
    try MpxVideoCompositor.composition(
      over: track, drawing: drawing, size: output, maxFrameRate: frameRate(of: track))
  }

  /// Where in the source each output pixel is read. Points are y down, as
  /// they are in the plan and in a track's transform.
  private func frameMap(of track: MpxVideoTrack, output: CGSize) -> MpxVideoFrameMap {
    let upright = track.uprightSize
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
    return MpxVideoFrameMap(
      of: track, outputToUpright: toSource,
      pixelStep: max(shown.width / output.width, shown.height / output.height))
  }
}
