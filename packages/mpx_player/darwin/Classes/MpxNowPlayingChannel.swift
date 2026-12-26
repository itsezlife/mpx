import Foundation

#if os(iOS)
  import Flutter
#elseif os(macOS)
  import FlutterMacOS
#endif

/// The channel between `AppleNowPlayingSurface` and `MpxNowPlaying`. Of several
/// surfaces the one opened last is served.
final class MpxNowPlayingChannel {
  private let channel: FlutterMethodChannel
  private var entry: MpxNowPlaying!
  private var surface: Int?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dev.mpx.now_playing", binaryMessenger: messenger)
    entry = MpxNowPlaying { [weak self] name, value in self?.heard(name, value) }
    channel.setMethodCallHandler { [weak self] call, result in
      result(self?.handle(call.method, call.arguments as? [String: Any] ?? [:]) ?? nil)
    }
  }

  func close() {
    channel.setMethodCallHandler(nil)
    // An engine that never had a surface leaves another's entry alone.
    if surface != nil { entry.close() }
    surface = nil
  }

  private func heard(_ name: String, _ value: Any?) {
    // The system promises no thread.
    guard Thread.isMainThread else {
      return DispatchQueue.main.async { [weak self] in self?.heard(name, value) }
    }
    guard let surface else { return }
    var command: [String: Any] = ["surface": surface, "name": name]
    command["value"] = value
    channel.invokeMethod("command", arguments: command)
  }

  private func handle(_ method: String, _ arguments: [String: Any]) -> Any? {
    let caller = arguments["surface"] as? Int
    if method == "open" {
      // What a surface before it, or before a hot restart, has left.
      entry.close()
      surface = caller
    }
    guard surface != nil, caller == surface else { return nil }
    switch method {
    case "show":
      // Told only when it is another one.
      if let cover = arguments["cover"] {
        entry.setCover(
          (cover as? [String: Any])?.mapValues { ($0 as? FlutterStandardTypedData)?.data ?? $0 })
      }
      entry.show(MpxNowPlayingItem(arguments["shown"] as? [String: Any]))
      entry.keepAwake(Set(arguments["wakes"] as? [String] ?? []))
    case "close":
      entry.close()
      surface = nil
    default: break
    }
    return nil
  }
}
