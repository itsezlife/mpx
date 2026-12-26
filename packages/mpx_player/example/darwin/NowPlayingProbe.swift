import MediaPlayer

#if os(iOS)
  import Flutter
  import UIKit
#else
  import FlutterMacOS
  import IOKit.pwr_mgt
#endif

/// The system's side of the media controls, in this example alone: what the
/// info centre and the command centre hold, and a command handed to the command
/// centre as the system hands it one.
///
/// The centre has no public way to be given a command, so this calls it by name
/// as the system does. Nothing leaves this app: another one that plays is never
/// told.
final class NowPlayingProbe {
  private static var shared: NowPlayingProbe?

  static func register(messenger: FlutterBinaryMessenger) {
    shared = NowPlayingProbe(messenger: messenger)
  }

  private let channel: FlutterMethodChannel
  private var center: MPRemoteCommandCenter { .shared() }

  private init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dev.mpx.now_playing_probe", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      let arguments = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "read": result(self?.info())
      case "offered": result(self?.offered())
      case "press":
        result(self?.press(arguments["command"] as? String ?? "", arguments["value"]))
      case "wakes": result(self?.wakes())
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  // MARK: What is shown

  private func info() -> [String: Any]? {
    let center = MPNowPlayingInfoCenter.default()
    guard let info = center.nowPlayingInfo else { return nil }
    var read: [String: Any] = [:]
    read["title"] = info[MPMediaItemPropertyTitle]
    read["performer"] = info[MPMediaItemPropertyArtist]
    read["album"] = info[MPMediaItemPropertyAlbumTitle]
    read["duration"] = info[MPMediaItemPropertyPlaybackDuration]
    read["position"] = info[MPNowPlayingInfoPropertyElapsedPlaybackTime]
    read["rate"] = info[MPNowPlayingInfoPropertyPlaybackRate]
    read["speed"] = info[MPNowPlayingInfoPropertyDefaultPlaybackRate]
    if let artwork = info[MPMediaItemPropertyArtwork] as? MPMediaItemArtwork,
      let image = artwork.image(at: CGSize(width: 100, height: 100))
    {
      read["artwork"] = [Double(image.size.width), Double(image.size.height)]
    }
    #if os(macOS)
      read["playing"] = center.playbackState == .playing
    #else
      read["playing"] = (info[MPNowPlayingInfoPropertyPlaybackRate] as? Double ?? 0) > 0
    #endif
    return read
  }

  // MARK: What is offered

  private var commands: [String: MPRemoteCommand] {
    [
      "play": center.playCommand, "pause": center.pauseCommand,
      "toggle": center.togglePlayPauseCommand, "stop": center.stopCommand,
      "previous": center.previousTrackCommand, "next": center.nextTrackCommand,
      "seekTo": center.changePlaybackPositionCommand,
      "skipForward": center.skipForwardCommand, "skipBackward": center.skipBackwardCommand,
      "setRepeat": center.changeRepeatModeCommand,
      "setShuffled": center.changeShuffleModeCommand,
      "setSpeed": center.changePlaybackRateCommand,
    ]
  }

  private func isOffered(_ command: MPRemoteCommand) -> Bool {
    command.value(forKey: "isSupportedAndEnabled") as? Bool ?? false
  }

  private func offered() -> [String: Any] {
    [
      "commands": commands.filter { isOffered($0.value) }.map(\.key),
      "disabled": commands.filter { !$0.value.isEnabled }.map(\.key),
      "skip": center.skipForwardCommand.preferredIntervals,
      "speeds": center.changePlaybackRateCommand.supportedPlaybackRates,
      "repeat": center.changeRepeatModeCommand.currentRepeatType.rawValue,
      "shuffle": center.changeShuffleModeCommand.currentShuffleType.rawValue,
    ]
  }

  // MARK: A press

  /// Whether the command was taken; nil when there is no button for it.
  private func press(_ name: String, _ value: Any?) -> Bool? {
    guard let command = commands[name], isOffered(command) else { return nil }
    let option: String? =
      switch name {
      case "seekTo": "kMRMediaRemoteOptionPlaybackPosition"
      case "skipForward", "skipBackward": "kMRMediaRemoteOptionSkipInterval"
      case "setSpeed": "kMRMediaRemoteOptionPlaybackRate"
      case "setRepeat": "kMRMediaRemoteOptionRepeatMode"
      case "setShuffled": "kMRMediaRemoteOptionShuffleMode"
      default: nil
      }
    var options: [String: Any] = [:]
    if let option, let value { options[option] = value }

    typealias Make =
      @convention(c) (AnyObject, Selector, UInt32, NSDictionary) -> Unmanaged<AnyObject>?
    typealias Invoke =
      @convention(c) (AnyObject, Selector, AnyObject, @escaping @convention(block) (AnyObject?) -> Void)
      -> Void
    let type = command.value(forKey: "mediaRemoteCommandType") as? UInt32 ?? 0
    let make = Selector(("newCommandEventWithCommandType:options:"))
    let event = unsafeBitCast(command.method(for: make), to: Make.self)(
      command, make, type, options as NSDictionary)
    guard let event = event?.takeRetainedValue() else { return false }
    let invoke = Selector(("invokeCommandWithEvent:completion:"))
    unsafeBitCast(command.method(for: invoke), to: Invoke.self)(command, invoke, event) { _ in }
    return true
  }

  // MARK: What is kept awake

  private func wakes() -> [String] {
    #if os(iOS)
      return UIApplication.shared.isIdleTimerDisabled ? ["screen"] : []
    #else
      var all: Unmanaged<CFDictionary>?
      IOPMCopyAssertionsByProcess(&all)
      let held = all?.takeRetainedValue() as? [NSNumber: [[String: Any]]] ?? [:]
      let own = held[NSNumber(value: ProcessInfo.processInfo.processIdentifier)] ?? []
      return own.map { "\($0[kIOPMAssertionTypeKey] ?? "") \($0[kIOPMAssertionNameKey] ?? "")" }
    #endif
  }
}
