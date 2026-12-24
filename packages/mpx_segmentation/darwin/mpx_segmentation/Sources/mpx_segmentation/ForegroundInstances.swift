import Accelerate
import CoreGraphics
import CoreVideo
import Foundation
import Vision

/// The subjects of a still, found by the system's foreground instance model.
/// Every call blocks; the plugin runs them on its own queue.
@available(iOS 17.0, macOS 14.0, *)
enum ForegroundInstances {
  /// One subject: its bounds in the still's pixels, origin at the top left,
  /// and one byte of coverage a pixel of them.
  struct Subject {
    let left: Int
    let top: Int
    let width: Int
    let height: Int
    let coverage: Data
  }

  enum Failure: Error {
    case badPixels
    case badMask
  }

  /// Whether the model runs here. The system version alone does not say: a
  /// simulator has the request and no way to compute it. A run over a blank
  /// tile answers it, and loads the model for the real one.
  static func canRun() -> Bool {
    let side = 64
    let blank = Data(count: side * side * 4)
    do {
      _ = try find(rgba: blank, width: side, height: side)
      return true
    } catch {
      return false
    }
  }

  /// The subjects of the still in `rgba`: premultiplied, sRGB, rows packed.
  static func find(rgba: Data, width: Int, height: Int) throws -> [Subject] {
    let handler = VNImageRequestHandler(cgImage: try image(rgba, width, height))
    let request = VNGenerateForegroundInstanceMaskRequest()
    try handler.perform([request])
    guard let found = request.results?.first else { return [] }
    return try found.allInstances.compactMap { instance in
      // A mask is a float for every pixel of the still: let each go before
      // the next is made.
      try autoreleasepool {
        let mask = try found.generateScaledMaskForImage(
          forInstances: IndexSet(integer: instance), from: handler)
        return try subject(mask, width, height)
      }
    }
  }

  private static func image(_ rgba: Data, _ width: Int, _ height: Int) throws -> CGImage {
    guard width > 0, height > 0, rgba.count == width * height * 4,
      let space = CGColorSpace(name: CGColorSpace.sRGB),
      let provider = CGDataProvider(data: rgba as CFData),
      let image = CGImage(
        width: width, height: height,
        bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
        space: space,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil,
        shouldInterpolate: false, intent: .defaultIntent)
    else { throw Failure.badPixels }
    return image
  }

  /// Cuts `mask`, 0 to 1 over the whole still, to the bounds of what it
  /// covers; nil when it covers nothing.
  private static func subject(_ mask: CVPixelBuffer, _ width: Int, _ height: Int) throws -> Subject? {
    guard CVPixelBufferGetWidth(mask) == width, CVPixelBufferGetHeight(mask) == height,
      CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent32Float
    else { throw Failure.badMask }
    CVPixelBufferLockBaseAddress(mask, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(mask) else { throw Failure.badMask }

    var bytes = [UInt8](repeating: 0, count: width * height)
    return try bytes.withUnsafeMutableBufferPointer { pixels -> Subject? in
      var source = vImage_Buffer(
        data: base, height: vImagePixelCount(height), width: vImagePixelCount(width),
        rowBytes: CVPixelBufferGetBytesPerRow(mask))
      var target = vImage_Buffer(
        data: pixels.baseAddress, height: vImagePixelCount(height),
        width: vImagePixelCount(width), rowBytes: width)
      guard
        vImageConvert_PlanarFtoPlanar8(&source, &target, 1, 0, vImage_Flags(kvImageNoFlags))
          == kvImageNoError
      else { throw Failure.badMask }

      var (left, right, top, bottom) = (width, -1, height, -1)
      for y in 0..<height {
        let row = y * width
        var first = 0
        while first < width, pixels[row + first] == 0 { first += 1 }
        if first == width { continue }
        var last = width - 1
        while last > right, pixels[row + last] == 0 { last -= 1 }
        left = min(left, first)
        right = max(right, last)
        top = min(top, y)
        bottom = y
      }
      guard bottom >= 0, let start = pixels.baseAddress else { return nil }

      let (columns, rows) = (right - left + 1, bottom - top + 1)
      var coverage = Data(capacity: columns * rows)
      for y in top...bottom {
        coverage.append(start + y * width + left, count: columns)
      }
      return Subject(left: left, top: top, width: columns, height: rows, coverage: coverage)
    }
  }
}
