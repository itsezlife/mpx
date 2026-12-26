import Foundation
import ImageIO
import MediaPlayer
import os.log

/// The picture of the system's media controls, read off the main thread and
/// scaled down to what they show.
final class MpxNowPlayingCover {
  private static let largestSide = 640

  private(set) var artwork: MPMediaItemArtwork?
  private var fetch: URLSessionDataTask?
  // Counts the pictures asked for: one that comes late is of another item.
  private var latest = 0

  /// Drops the picture, then reads the one `values` names, if any: the `bytes`
  /// of an image, the `path` of a file or a `uri`. `came` is called on the main
  /// thread once it is there.
  func load(_ values: [String: Any]?, _ came: @escaping () -> Void) {
    fetch?.cancel()
    fetch = nil
    artwork = nil
    latest += 1
    guard let values else { return }
    let mine = latest
    let read = { [weak self] (data: Data?) in
      let image = data.flatMap(Self.image)
      DispatchQueue.main.async {
        guard let self, self.latest == mine else { return }
        guard let image else {
          return os_log("a now-playing cover is no picture", type: .info)
        }
        self.artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        came()
      }
    }
    if let bytes = values["bytes"] as? Data {
      DispatchQueue.global(qos: .utility).async { read(bytes) }
    } else if let url = Self.url(values) {
      fetch = URLSession.shared.dataTask(with: url) { data, _, _ in read(data) }
      fetch?.resume()
    }
  }

  private static func url(_ values: [String: Any]) -> URL? {
    if let path = values["path"] as? String { return URL(fileURLWithPath: path) }
    return (values["uri"] as? String).flatMap { URL(string: $0) }
  }

  #if os(iOS)
    private typealias Picture = UIImage
  #else
    private typealias Picture = NSImage
  #endif

  private static func image(_ data: Data) -> Picture? {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: largestSide,
    ]
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { return nil }
    #if os(iOS)
      return UIImage(cgImage: image)
    #else
      return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    #endif
  }
}
