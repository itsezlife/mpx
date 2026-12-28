import MediaPlayer

#if os(iOS)
  import UIKit
#endif

/// What `AppleNowPlayingSurface` has the system show.
struct MpxNowPlayingItem {
  let title: String
  let performer: String?
  let album: String?
  let isPlaying: Bool
  let position: TimeInterval
  let duration: TimeInterval?
  let speed: Double
  let controls: Set<String>
  let skipBy: TimeInterval
  let speeds: [Double]
  let repeats: MPRepeatType
  let isShuffled: Bool

  /// How fast the position moves.
  var rate: Double { isPlaying ? speed : 0 }

  init?(_ values: [String: Any]?) {
    guard let values, let title = values["title"] as? String else { return nil }
    self.title = title
    performer = values["performer"] as? String
    album = values["album"] as? String
    isPlaying = values["isPlaying"] as? Bool ?? false
    position = Self.seconds(values["position"]) ?? 0
    duration = Self.seconds(values["duration"])
    speed = values["speed"] as? Double ?? 1
    controls = Set(values["controls"] as? [String] ?? [])
    skipBy = Self.seconds(values["skipBy"]) ?? 0
    speeds = values["speeds"] as? [Double] ?? []
    repeats =
      switch values["repeat"] as? String {
      case "one": .one
      case "all": .all
      default: .off
      }
    isShuffled = values["isShuffled"] as? Bool ?? false
  }

  private static func seconds(_ value: Any?) -> TimeInterval? {
    (value as? Int64).map { Double($0) / 1_000_000 }
  }
}

/// The app's entry in the system's media controls. It knows no player and
/// leaves the app's sound alone. Main thread only.
final class MpxNowPlaying {
  private let info = MPNowPlayingInfoCenter.default()
  private let buttons: [MpxNowPlayingButton]
  private let cover = MpxNowPlayingCover()
  private var item: MpxNowPlayingItem?
  private var shownAt: TimeInterval = 0
  #if os(iOS)
    private var keepsScreenOn = false
  #else
    private var activities: [String: NSObjectProtocol] = [:]
  #endif

  /// `heard` is told each command by its name, with its value.
  init(heard: @escaping (String, Any?) -> Void) {
    buttons = MpxNowPlayingButton.all(of: .shared(), heard)
  }

  func show(_ item: MpxNowPlayingItem?) {
    self.item = item
    shownAt = ProcessInfo.processInfo.systemUptime
    if let item {
      let center = MPRemoteCommandCenter.shared()
      center.skipForwardCommand.preferredIntervals = [NSNumber(value: item.skipBy)]
      center.skipBackwardCommand.preferredIntervals = [NSNumber(value: item.skipBy)]
      center.changePlaybackRateCommand.supportedPlaybackRates = item.speeds.map {
        NSNumber(value: $0)
      }
      center.changeRepeatModeCommand.currentRepeatType = item.repeats
      center.changeShuffleModeCommand.currentShuffleType = item.isShuffled ? .items : .off
    }
    for button in buttons {
      button.offer(item?.controls.contains(button.control) ?? false)
    }
    tell()
  }

  /// Shows another picture with the item, or none.
  func setCover(_ values: [String: Any]?) {
    cover.load(values) { [weak self] in self?.tell() }
  }

  func close() {
    setCover(nil)
    show(nil)
    for button in buttons { button.leave() }
    keepAwake([])
  }

  // MARK: What stays awake

  // A Mac may put an app that plays unseen to sleep, and itself with it. On iOS
  // the app's sound keeps the app going, so only the screen can be asked for.
  func keepAwake(_ wakes: Set<String>) {
    #if os(iOS)
      let screen = wakes.contains("screen")
      // The app's one switch: left alone by who did not turn it.
      if screen != keepsScreenOn { UIApplication.shared.isIdleTimerDisabled = screen }
      keepsScreenOn = screen
    #else
      let wanted: [String: ProcessInfo.ActivityOptions] = [
        "app": .userInitiated, "screen": .idleDisplaySleepDisabled,
      ]
      for (wake, options) in wanted {
        if wakes.contains(wake) {
          if activities[wake] == nil {
            activities[wake] = ProcessInfo.processInfo.beginActivity(
              options: options, reason: "Playing")
          }
        } else if let activity = activities.removeValue(forKey: wake) {
          ProcessInfo.processInfo.endActivity(activity)
        }
      }
    #endif
  }

  // MARK: The entry

  private func tell() {
    guard let item else {
      info.nowPlayingInfo = nil
      #if os(macOS)
        info.playbackState = .stopped
      #endif
      return
    }
    // The system counts on from the moment it is told, which for a cover that
    // came late is not the one the position is of.
    let since = ProcessInfo.processInfo.systemUptime - shownAt
    let position = min(item.position + since * item.rate, item.duration ?? .infinity)
    var values: [String: Any] = [
      MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
      MPMediaItemPropertyTitle: item.title,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
      MPNowPlayingInfoPropertyPlaybackRate: item.rate,
      MPNowPlayingInfoPropertyDefaultPlaybackRate: item.speed,
    ]
    values[MPMediaItemPropertyArtist] = item.performer
    values[MPMediaItemPropertyAlbumTitle] = item.album
    values[MPMediaItemPropertyPlaybackDuration] = item.duration
    values[MPMediaItemPropertyArtwork] = cover.artwork
    info.nowPlayingInfo = values
    #if os(macOS)
      // A Mac has no session to tell it by.
      info.playbackState = item.isPlaying ? .playing : .paused
    #endif
  }
}

/// One command of the system's center: offered, or not there at all.
final class MpxNowPlayingButton {
  /// The control it belongs to.
  let control: String
  private let command: MPRemoteCommand
  private let heard: (MPRemoteCommandEvent) -> Void
  private var target: Any?

  private init(
    _ control: String, _ command: MPRemoteCommand,
    _ heard: @escaping (MPRemoteCommandEvent) -> Void
  ) {
    self.control = control
    self.command = command
    self.heard = heard
  }

  static func all(
    of center: MPRemoteCommandCenter, _ heard: @escaping (String, Any?) -> Void
  ) -> [MpxNowPlayingButton] {
    func plain(_ control: String, _ command: MPRemoteCommand, _ name: String)
      -> MpxNowPlayingButton
    {
      MpxNowPlayingButton(control, command) { _ in heard(name, nil) }
    }
    // A command says its value in an event of its own.
    func valued<Event: MPRemoteCommandEvent>(
      _ control: String, _ command: MPRemoteCommand, _ name: String,
      _ value: @escaping (Event) -> Any
    ) -> MpxNowPlayingButton {
      MpxNowPlayingButton(control, command) { event in
        if let event = event as? Event { heard(name, value(event)) }
      }
    }
    func microseconds(_ time: TimeInterval) -> Int64 { Int64((time * 1_000_000).rounded()) }
    return [
      plain("playPause", center.playCommand, "play"),
      plain("playPause", center.pauseCommand, "pause"),
      plain("playPause", center.togglePlayPauseCommand, "toggle"),
      plain("stop", center.stopCommand, "stop"),
      plain("previous", center.previousTrackCommand, "previous"),
      plain("next", center.nextTrackCommand, "next"),
      valued("seek", center.changePlaybackPositionCommand, "seekTo") {
        (event: MPChangePlaybackPositionCommandEvent) in microseconds(event.positionTime)
      },
      valued("skip", center.skipForwardCommand, "skip") {
        (event: MPSkipIntervalCommandEvent) in microseconds(event.interval)
      },
      valued("skip", center.skipBackwardCommand, "skip") {
        (event: MPSkipIntervalCommandEvent) in microseconds(-event.interval)
      },
      valued("repeat", center.changeRepeatModeCommand, "setRepeat") {
        (event: MPChangeRepeatModeCommandEvent) in
        switch event.repeatType {
        case .one: "one"
        case .all: "all"
        default: "off"
        }
      },
      valued("shuffle", center.changeShuffleModeCommand, "setShuffled") {
        (event: MPChangeShuffleModeCommandEvent) in event.shuffleType != .off
      },
      valued("speed", center.changePlaybackRateCommand, "setSpeed") {
        (event: MPChangePlaybackRateCommandEvent) in Double(event.playbackRate)
      },
    ]
  }

  func offer(_ isOffered: Bool) {
    command.isEnabled = isOffered
    if isOffered, target == nil {
      target = command.addTarget { [heard] event in
        heard(event)
        return .success
      }
    } else if !isOffered, let target {
      command.removeTarget(target)
      self.target = nil
    }
  }

  /// Leaves the command, not offered, as the app found it: the center is shared
  /// with whatever else the app has.
  func leave() {
    offer(false)
    command.isEnabled = true
  }
}
