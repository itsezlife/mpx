import AVFoundation
import Foundation

#if os(iOS)
  import UIKit
#else
  import CoreAudio
#endif

extension Notification.Name {
  /// The output the Mac plays on went away. Posted by `MpxSoundSystem`, since
  /// the system has no notification of its own for it.
  public static let mpxSoundOutputGone = Notification.Name("dev.mpx.sound.outputGone")
}

/// Which outputs went away, from what the system lists. It tells of the list
/// and of the output in use apart, in either order.
struct MpxSoundDeviceWatch {
  private var output: UInt32
  private var left: (device: UInt32, at: TimeInterval)?

  init(output: UInt32) { self.output = output }

  /// Whether the output in use went away, given all `devices`, the `output`
  /// in use and the time in seconds.
  mutating func changed(devices: [UInt32], output: UInt32, now: TimeInterval) -> Bool {
    if output != self.output {
      left = (self.output, now)
      self.output = output
    }
    guard let left, !devices.contains(left.device) else { return false }
    self.left = nil
    return now - left.at < 1
  }
}

#if os(iOS)
  /// The app's one audio session.
  final class MpxAudioSessionCalls: MpxSoundSession {
    private var session: AVAudioSession {
      assert(!Thread.isMainThread, "a call of the audio session on the main thread")
      return AVAudioSession.sharedInstance()
    }

    private static let categories: [String: AVAudioSession.Category] = [
      "ambient": .ambient, "soloAmbient": .soloAmbient, "playback": .playback,
      "playAndRecord": .playAndRecord,
    ]
    private static let modes: [String: AVAudioSession.Mode] = [
      "standard": .default, "spokenAudio": .spokenAudio, "moviePlayback": .moviePlayback,
      "videoRecording": .videoRecording, "voiceChat": .voiceChat, "videoChat": .videoChat,
      "measurement": .measurement,
    ]
    private static let options: [String: AVAudioSession.CategoryOptions] = [
      "mixWithOthers": .mixWithOthers, "duckOthers": .duckOthers,
      "interruptSpokenAudio": .interruptSpokenAudioAndMixWithOthers,
      // By value: its name differs between the SDKs.
      "allowBluetoothHandsFree": AVAudioSession.CategoryOptions(rawValue: 0x4),
      "allowBluetoothMusic": .allowBluetoothA2DP, "allowAirPlay": .allowAirPlay,
      "defaultToSpeaker": .defaultToSpeaker,
    ]

    private typealias Setup = (
      AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions
    )

    private func parts(_ setup: MpxSoundSetup) -> Setup {
      let options = setup.options.compactMap { Self.options[$0] }
      return (
        Self.categories[setup.category] ?? .playback, Self.modes[setup.mode] ?? .default,
        AVAudioSession.CategoryOptions(options)
      )
    }

    func isSet(to setup: MpxSoundSetup) -> Bool {
      let session = session
      let (category, mode, options) = parts(setup)
      // The system says of ambient that it mixes, whether or not it was asked.
      let implied: AVAudioSession.CategoryOptions = category == .ambient ? .mixWithOthers : []
      return session.category == category && session.mode == mode
        && session.categoryOptions.union(implied) == options.union(implied)
    }

    func set(_ setup: MpxSoundSetup) throws {
      let (category, mode, options) = parts(setup)
      try session.setCategory(category, mode: mode, options: options)
    }

    func activate() throws { try session.setActive(true) }

    func deactivate() {
      // It is off afterwards also when it says that something still played.
      try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    func overrideToSpeaker(_ speaker: Bool) throws {
      try session.overrideOutputAudioPort(speaker ? .speaker : .none)
    }

    func prefer(_ input: MpxSoundInput) throws {
      let session = session
      let port: AVAudioSessionPortDescription?
      switch input {
      case .system: port = nil
      case .headset:
        port = session.availableInputs?.first { Self.headsets.contains($0.portType) }
      case .port(let uid): port = session.availableInputs?.first { $0.uid == uid }
      }
      guard session.preferredInput?.uid != port?.uid else { return }
      try session.setPreferredInput(port)
    }

    private static let headsets: Set<AVAudioSession.Port> = [
      .headphones, .headsetMic, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE,
    ]

    var hasHeadset: Bool {
      session.currentRoute.outputs.contains { Self.headsets.contains($0.portType) }
    }

    var otherAppPlays: Bool { session.secondaryAudioShouldBeSilencedHint }
  }
#endif

/// Hears the system for a hand, on the thread the system speaks on.
final class MpxSoundSystem {
  private var observers: [NSObjectProtocol] = []

  static func session() -> MpxSoundSession? {
    #if os(iOS)
      return MpxAudioSessionCalls()
    #else
      return nil
    #endif
  }

  private func observe(_ name: Notification.Name, _ heard: @escaping (Notification) -> Void) {
    observers.append(
      NotificationCenter.default.addObserver(
        forName: name, object: nil, queue: nil, using: heard))
  }

  #if os(iOS)
    private var watchesNear = false
    private let near: (Bool) -> Void
    private var isNear = false

    init(_ hand: MpxSoundHand, near: @escaping (Bool) -> Void) {
      self.near = near
      observe(AVAudioSession.interruptionNotification) { [weak hand] note in
        let info = note.userInfo
        switch (info?[AVAudioSessionInterruptionTypeKey] as? UInt)
          .flatMap(AVAudioSession.InterruptionType.init)
        {
        case .began:
          hand?.interrupted()
          // Told late, of a time the app was asleep, and with no end to come.
          if info?[AVAudioSessionInterruptionReasonKey] as? UInt == 1 {
            hand?.interruptionEnded(resumes: true)
          }
        case .ended:
          let options = AVAudioSession.InterruptionOptions(
            rawValue: info?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
          hand?.interruptionEnded(resumes: options.contains(.shouldResume))
        default: break
        }
      }
      observe(AVAudioSession.routeChangeNotification) { [weak hand] note in
        let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
        hand?.routeChanged(
          outputGone: reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue)
      }
      observe(AVAudioSession.mediaServicesWereResetNotification) { [weak hand] _ in
        hand?.servicesReset()
      }
      observe(AVAudioSession.silenceSecondaryAudioHintNotification) { [weak hand] note in
        let type = note.userInfo?[AVAudioSessionSilenceSecondaryAudioHintTypeKey] as? UInt
        hand?.otherApp(
          plays: type == AVAudioSession.SilenceSecondaryAudioHintType.begin.rawValue)
      }
      observe(UIApplication.didBecomeActiveNotification) { [weak hand] _ in hand?.returned() }
      observe(UIDevice.proximityStateDidChangeNotification) { [weak self] _ in
        self?.tellNear()
      }
    }

    /// Turns the sensor at the earpiece on or off. On the main thread, as all
    /// of the device's interface.
    func watchNear(_ watches: Bool) {
      guard watches != watchesNear else { return }
      watchesNear = watches
      UIDevice.current.isProximityMonitoringEnabled = watches
      tellNear()
    }

    private func tellNear() {
      let isNear = watchesNear && UIDevice.current.proximityState
      guard isNear != self.isNear else { return }
      self.isNear = isNear
      near(isNear)
    }

    func close() {
      watchNear(false)
      observers.forEach(NotificationCenter.default.removeObserver)
      observers = []
    }
  #else
    private let queue = DispatchQueue(label: "dev.mpx.sound.devices")
    private var watch: MpxSoundDeviceWatch
    private var listener: AudioObjectPropertyListenerBlock?

    private static let properties = [
      kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice,
    ].map {
      AudioObjectPropertyAddress(
        mSelector: $0, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
    }

    init(_ hand: MpxSoundHand, near: @escaping (Bool) -> Void) {
      watch = MpxSoundDeviceWatch(output: Self.output())
      observe(.mpxSoundOutputGone) { [weak hand] _ in hand?.routeChanged(outputGone: true) }
      let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.look() }
      self.listener = listener
      for var property in Self.properties {
        AudioObjectAddPropertyListenerBlock(
          AudioObjectID(kAudioObjectSystemObject), &property, queue, listener)
      }
    }

    private func look() {
      let isGone = watch.changed(
        devices: Self.list(Self.properties[0]), output: Self.output(),
        now: ProcessInfo.processInfo.systemUptime)
      if isGone { NotificationCenter.default.post(name: .mpxSoundOutputGone, object: nil) }
    }

    private static func output() -> AudioObjectID { list(properties[1]).first ?? 0 }

    private static func list(_ property: AudioObjectPropertyAddress) -> [AudioObjectID] {
      var property = property
      let system = AudioObjectID(kAudioObjectSystemObject)
      var size: UInt32 = 0
      guard AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size) == noErr else {
        return []
      }
      var found = [AudioObjectID](
        repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
      guard !found.isEmpty,
        AudioObjectGetPropertyData(system, &property, 0, nil, &size, &found) == noErr
      else { return [] }
      return Array(found.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    func watchNear(_ watches: Bool) {}

    func close() {
      observers.forEach(NotificationCenter.default.removeObserver)
      observers = []
      guard let listener else { return }
      self.listener = nil
      for var property in Self.properties {
        AudioObjectRemovePropertyListenerBlock(
          AudioObjectID(kAudioObjectSystemObject), &property, queue, listener)
      }
    }
  #endif
}

extension AVCaptureSession {
  /// Leaves the app's audio session to the arbiter when there is one: the
  /// system does not change its category for the microphone, so whoever records
  /// with it files a claim first. Called before the session starts.
  public func mpxLeaveSoundToArbiter() {
    #if os(iOS)
      automaticallyConfiguresApplicationAudioSession = !MpxSoundHand.isOpen
    #endif
  }
}
