import CoreGraphics
import Metal
import simd

/// Where a picture over a video stands: its middle, its size, its turn and
/// whether it is flipped, in pixels of the upright source, y down.
///
/// The picture is scaled to `size`, mirrored left to right, turned, then put
/// with its middle at `center`.
public struct MpxVideoPlacement {
  let center: CGPoint
  let size: CGSize
  /// Radians, clockwise.
  let angle: CGFloat
  let mirrored: Bool

  public init(center: CGPoint, size: CGSize, angle: CGFloat = 0, mirrored: Bool = false) {
    self.center = center
    self.size = size
    self.angle = angle
    self.mirrored = mirrored
  }

  /// Over all of an upright frame of `size`.
  static func whole(of size: CGSize) -> MpxVideoPlacement {
    MpxVideoPlacement(center: CGPoint(x: size.width / 2, y: size.height / 2), size: size)
  }
}

/// A picture that moves over a video, one loop of it played again and again.
public final class MpxVideoMovingOverlay {
  let frames: MpxFrameLoop
  let placement: MpxVideoPlacement

  /// `path` is a file of frames. Fails when it is not one.
  public init(path: String, placement: MpxVideoPlacement) throws {
    frames = try MpxFrameLoop(path: path)
    self.placement = placement
  }
}

/// A picture to blend over one frame.
struct MpxVideoLayer {
  let texture: MTLTexture
  /// What takes the texture back once nothing holds it.
  let owner: AnyObject?
  let place: MpxVideoLayerPlace
}

/// Where a picture lands on the output, in the numbers a pass draws it with.
struct MpxVideoLayerPlace {
  /// A place in the picture, from 0 to 1, to an output pixel.
  let toOutput: CGAffineTransform
  /// How far the place in the picture moves over one output pixel: `a`, `b`
  /// to the right and `c`, `d` down.
  let step: CGAffineTransform
  /// The picture as drawn, in output pixels.
  let size: CGSize
  /// Pixels of the picture under one output pixel.
  let reduction: CGFloat

  /// The place of a picture of `pixels` that stands at `placement` over the
  /// source of `map`.
  init(_ placement: MpxVideoPlacement, over map: MpxVideoFrameMap, pixels: CGSize) {
    toOutput =
      CGAffineTransform(translationX: -0.5, y: -0.5)
      .concatenating(
        CGAffineTransform(
          scaleX: placement.mirrored ? -placement.size.width : placement.size.width,
          y: placement.size.height)
      )
      .concatenating(CGAffineTransform(rotationAngle: placement.angle))
      .concatenating(
        CGAffineTransform(translationX: placement.center.x, y: placement.center.y)
      )
      .concatenating(map.sourceToOutput)
    step = toOutput.inverted()
    size = CGSize(width: hypot(toOutput.a, toOutput.b), height: hypot(toOutput.c, toOutput.d))
    reduction = max(pixels.width / size.width, pixels.height / size.height)
  }

  /// The corners of a triangle strip on an output of `output`: the place on it
  /// from -1 to 1, y up, then the one in the picture. They reach a pixel past
  /// the picture, for its edge to fade in.
  func corners(on output: CGSize) -> [SIMD4<Float>] {
    let margin = CGSize(width: 1 / size.width, height: 1 / size.height)
    return [(0, 0), (1, 0), (0, 1), (1, 1)].map { (right: CGFloat, down: CGFloat) in
      let place = CGPoint(
        x: right + (right * 2 - 1) * margin.width, y: down + (down * 2 - 1) * margin.height)
      let pixel = place.applying(toOutput)
      return SIMD4(
        Float(pixel.x / output.width * 2 - 1), Float(1 - pixel.y / output.height * 2),
        Float(place.x), Float(place.y))
    }
  }
}
