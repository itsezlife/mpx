import CoreImage
import CoreVideo
import Foundation

/// The pictures a round video makes itself: the frames between two cameras and
/// the first one as a small image. On the recorder's queue.
final class RoundPictures {
  // The colours are mixed as the encoder takes them, without a conversion.
  private let context = CIContext(
    options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])
  private var pool: CVPixelBufferPool?
  private var poolSize = CGSize.zero

  /// `new` over `old`, `amount` of it from 0 to 1. An `old` of another shape
  /// covers `new`'s from its centre.
  func mix(_ old: CVPixelBuffer, _ new: CVPixelBuffer, amount: Double) -> CVPixelBuffer? {
    let above = CIImage(cvPixelBuffer: new)
    let size = above.extent.size
    guard let output = buffer(size) else { return nil }
    let faded = above.applyingFilter(
      "CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: amount)])
    let below = Self.covering(CIImage(cvPixelBuffer: old), size)
    context.render(
      faded.composited(over: below), to: output, bounds: above.extent, colorSpace: nil)
    return output
  }

  /// The centre square of `picture` as a JPEG of `side`.
  func jpeg(of picture: CVPixelBuffer, side: Int) -> Data? {
    let size = CGSize(width: side, height: side)
    let square = Self.covering(CIImage(cvPixelBuffer: picture), size)
      .cropped(to: CGRect(origin: .zero, size: size))
    guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
    return context.jpegRepresentation(
      of: square, colorSpace: space,
      options: [
        CIImageRepresentationOption(
          rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.87
      ])
  }

  private static func covering(_ image: CIImage, _ size: CGSize) -> CIImage {
    let from = image.extent.size
    if from == size { return image }
    let scale = max(size.width / from.width, size.height / from.height)
    return image.transformed(
      by: CGAffineTransform(
        translationX: (size.width - from.width * scale) / 2,
        y: (size.height - from.height * scale) / 2
      ).scaledBy(x: scale, y: scale))
  }

  private func buffer(_ size: CGSize) -> CVPixelBuffer? {
    if pool == nil || poolSize != size {
      poolSize = size
      pool = nil
      CVPixelBufferPoolCreate(
        nil, nil,
        [
          kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
          kCVPixelBufferWidthKey: Int(size.width),
          kCVPixelBufferHeightKey: Int(size.height),
          kCVPixelBufferIOSurfacePropertiesKey: [String: Any](),
        ] as CFDictionary, &pool)
    }
    guard let pool else { return nil }
    var output: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &output)
    return output
  }
}
