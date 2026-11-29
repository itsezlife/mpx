import Foundation

#if os(iOS)
  import Flutter
  import QuickLook
  import UIKit
#elseif os(macOS)
  import AppKit
  import FlutterMacOS
#endif

/// Opens a file with the system: on iOS a Quick Look preview over the app,
/// whose share button offers the other apps and Save to Files; on macOS the
/// app the system picks for its type, and Show in Finder.
///
/// The file is first copied into a temporary folder under the name the user
/// knows (a cache file has no name of its own and often no extension, which
/// both Quick Look and the system read); a copy of the same source (path,
/// size and time) is reused, and copies older than a day go. Needs no build
/// condition: nothing here touches the Photos library.
enum FileOpen {
  /// Answers `opened`, `noHandler` or `missing`.
  static func open(_ args: [String: Any], done: @escaping (Any?) -> Void) {
    let path = args["path"] as? String ?? ""
    let name = args["name"] as? String ?? ""
    DispatchQueue.global(qos: .userInitiated).async {
      let prepared: URL?
      do {
        prepared = try copy(path: path, name: name)
      } catch {
        return DispatchQueue.main.async {
          done(FlutterError(code: "failed", message: "\(type(of: error))", details: nil))
        }
      }
      DispatchQueue.main.async {
        guard let url = prepared else { return done("missing") }
        done(present(url))
      }
    }
  }

  /// Shows the file at `path` selected in the Finder; `missing` when it is
  /// gone, `unavailable` off macOS.
  static func reveal(_ args: [String: Any]) -> String {
    #if os(macOS)
      let url = URL(fileURLWithPath: args["path"] as? String ?? "")
      guard FileManager.default.fileExists(atPath: url.path) else { return "missing" }
      NSWorkspace.shared.activateFileViewerSelecting([url])
      return "opened"
    #else
      return "unavailable"
    #endif
  }

  // MARK: - Presenting

  #if os(iOS)
    private static var preview: Preview?

    private static func present(_ url: URL) -> String {
      guard let host = MpxLibraryPlugin.topController() else { return "noHandler" }
      let source = Preview(url)
      let controller = QLPreviewController()
      controller.dataSource = source
      controller.delegate = source
      // Quick Look keeps no strong reference to its data source.
      preview = source
      source.onDismiss = { preview = nil }
      host.present(controller, animated: true)
      return "opened"
    }

    private final class Preview: NSObject, QLPreviewControllerDataSource,
      QLPreviewControllerDelegate
    {
      let url: URL
      var onDismiss: (() -> Void)?

      init(_ url: URL) { self.url = url }

      func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

      func previewController(_ controller: QLPreviewController, previewItemAt index: Int)
        -> QLPreviewItem
      {
        url as NSURL
      }

      func previewControllerDidDismiss(_ controller: QLPreviewController) { onDismiss?() }
    }
  #elseif os(macOS)
    private static func present(_ url: URL) -> String {
      NSWorkspace.shared.open(url) ? "opened" : "noHandler"
    }
  #endif

  // MARK: - The named copy

  private static func copy(path: String, name: String) throws -> URL? {
    let manager = FileManager.default
    var isFolder: ObjCBool = false
    guard manager.fileExists(atPath: path, isDirectory: &isFolder), !isFolder.boolValue else {
      return nil
    }
    let source = URL(fileURLWithPath: path)
    let root = manager.temporaryDirectory.appendingPathComponent(
      "mpx_library_open", isDirectory: true)
    try manager.createDirectory(at: root, withIntermediateDirectories: true)
    sweep(root)
    let facts = try manager.attributesOfItem(atPath: path)
    let size = (facts[.size] as? NSNumber)?.int64Value ?? 0
    let time = Int64(((facts[.modificationDate] as? Date) ?? Date()).timeIntervalSince1970 * 1000)
    let folder = root.appendingPathComponent(
      "\(UInt(bitPattern: path.hashValue))-\(size)-\(time)", isDirectory: true)
    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
    let target = folder.appendingPathComponent(safeName(name, fallback: source.lastPathComponent))
    if let existing = try? manager.attributesOfItem(atPath: target.path),
      (existing[.size] as? NSNumber)?.int64Value == size
    {
      return target
    }
    try? manager.removeItem(at: target)
    try manager.copyItem(at: source, to: target)
    return target
  }

  private static func sweep(_ root: URL) {
    let manager = FileManager.default
    let old = Date().addingTimeInterval(-24 * 60 * 60)
    let folders =
      (try? manager.contentsOfDirectory(
        at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    for folder in folders {
      let date = (try? folder.resourceValues(forKeys: [.contentModificationDateKey]))?
        .contentModificationDate
      if let date, date < old { try? manager.removeItem(at: folder) }
    }
  }

  /// `name` without folders; `fallback` when nothing is left.
  private static func safeName(_ name: String, fallback: String) -> String {
    let base = name.components(separatedBy: CharacterSet(charactersIn: "/\\")).last ?? ""
    let trimmed = base.trimmingCharacters(in: .whitespaces)
    return trimmed.isEmpty || trimmed == "." || trimmed == ".." ? fallback : trimmed
  }
}
