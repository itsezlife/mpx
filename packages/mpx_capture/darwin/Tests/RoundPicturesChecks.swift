import CoreGraphics
import CoreVideo
import Foundation
import ImageIO

/// What the round recorder draws between two cameras.
enum RoundPicturesChecks {
  static func mixes() throws {
    let pictures = RoundPictures()
    let black = try plain(48, 64, 0)
    let white = try plain(48, 64, 200)
    let wide = try plain(64, 48, 0)
    for old in [black, wide] {
      for (amount, expected) in [(0.0, 0), (0.25, 50), (0.5, 100), (1.0, 200)] {
        guard let mixed = pictures.mix(old, white, amount: amount) else {
          throw Failed(message: "no picture")
        }
        for (x, y) in [(1, 1), (24, 32), (46, 62)] {
          let value = grey(mixed, x, y)
          try expect(
            abs(value - expected) <= 3, "\(amount) at \(x), \(y): \(value), not \(expected)")
        }
      }
    }
  }

  static func covers() throws {
    guard let data = RoundPictures().jpeg(of: try plain(48, 64, 200), side: 40),
      let source = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { throw Failed(message: "no image") }
    try expect(image.width == 40 && image.height == 40, "\(image.width) x \(image.height)")
  }

  private static func plain(_ width: Int, _ height: Int, _ value: UInt8) throws -> CVPixelBuffer {
    var made: CVPixelBuffer?
    CVPixelBufferCreate(
      nil, width, height, kCVPixelFormatType_32BGRA,
      [kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary, &made)
    guard let buffer = made else { throw Failed(message: "no buffer") }
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    let row = CVPixelBufferGetBytesPerRow(buffer)
    let bytes = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
    for y in 0..<height {
      for x in 0..<width * 4 { bytes[y * row + x] = x % 4 == 3 ? 255 : value }
    }
    return buffer
  }

  private static func grey(_ buffer: CVPixelBuffer, _ x: Int, _ y: Int) -> Int {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    let bytes = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
    return Int(bytes[y * CVPixelBufferGetBytesPerRow(buffer) + x * 4 + 1])
  }
}
