import CoreGraphics
import Foundation

/// The pixels of a decoded picture as the channel carries them.
struct MpxPixels {
  let width: Int
  let height: Int
  /// Premultiplied RGBA, four bytes a pixel, rows packed.
  let rgba: Data

  /// Draws [image] in [space], scaled down into the box, aspect kept and never
  /// scaled up (a generator's maximum size is a bound it may not meet
  /// exactly). Nil when the context cannot be made.
  init?(of image: CGImage, maxWidth: Double, maxHeight: Double, space: CGColorSpace) {
    let scale = min(
      1, min(maxWidth / Double(image.width), maxHeight / Double(image.height)))
    let width = max(1, Int((Double(image.width) * scale).rounded()))
    let height = max(1, Int((Double(image.height) * scale).rounded()))
    let rowBytes = width * 4
    var pixels = Data(count: rowBytes * height)
    let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: rowBytes, space: space,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.interpolationQuality = .medium
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard drawn else { return nil }
    self.width = width
    self.height = height
    rgba = pixels
  }
}
