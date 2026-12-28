import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

#if os(iOS)
  import Flutter
#elseif os(macOS)
  import FlutterMacOS
#endif

/// Encodes rendered pixels through ImageIO (the Dart `PlatformPixelEncoder`):
/// JPEG and PNG; the system has no WebP encoder. One still at a time, so two
/// large ones are never held at once.
enum PixelCodec {
  private struct Failure: Error {
    let code: String
    let message: String
  }

  private static let queue = DispatchQueue(
    label: "dev.mpx.capture.pixels", qos: .userInitiated)

  /// Answers `pixelsEncode` on the main thread; the error's code is the Dart
  /// `PixelEncodeFailed.code`.
  static func handle(_ args: [String: Any], result: @escaping FlutterResult) {
    queue.async {
      let answer: Any
      do {
        answer = try autoreleasepool { try encode(args) }
      } catch {
        if let output = args["output"] as? String {
          try? FileManager.default.removeItem(atPath: output)
        }
        let failure = error as? Failure
        answer = FlutterError(
          code: failure?.code ?? "failed",
          message: failure?.message ?? error.localizedDescription, details: nil)
      }
      DispatchQueue.main.async { result(answer) }
    }
  }

  private static func encode(_ args: [String: Any]) throws -> [String: Any] {
    guard let rgba = (args["rgba"] as? FlutterStandardTypedData)?.data,
      let width = args["width"] as? Int, let height = args["height"] as? Int,
      let format = args["format"] as? String, let quality = args["quality"] as? Int,
      let alpha = args["alpha"] as? Bool, rgba.count == width * height * 4
    else { throw Failure(code: "failed", message: "pixelsEncode: bad arguments") }
    let type: UTType
    switch format {
    case "jpeg": type = .jpeg
    case "png": type = .png
    default: throw Failure(code: "unsupportedFormat", message: format)
    }
    // Opaque, the alpha is skipped: the colours, multiplied by it, are already
    // what shows over black.
    let info: CGImageAlphaInfo = alpha && type != .jpeg ? .premultipliedLast : .noneSkipLast
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let provider = CGDataProvider(data: rgba as CFData),
      let image = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: width * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: info.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    else { throw Failure(code: "failed", message: "no image of \(width) x \(height)") }
    let data = NSMutableData()
    guard
      let destination = CGImageDestinationCreateWithData(
        data, type.identifier as CFString, 1, nil)
    else { throw Failure(code: "failed", message: "no \(format) encoder") }
    let properties = [
      kCGImageDestinationLossyCompressionQuality: Double(min(max(quality, 0), 100)) / 100
    ]
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
      throw Failure(code: "failed", message: "cannot encode a \(format)")
    }
    guard let output = args["output"] as? String else {
      return ["size": data.length, "bytes": FlutterStandardTypedData(bytes: data as Data)]
    }
    do {
      try (data as Data).write(to: URL(fileURLWithPath: output), options: .atomic)
    } catch {
      throw Failure(code: "unwritable", message: error.localizedDescription)
    }
    return ["size": data.length]
  }
}
