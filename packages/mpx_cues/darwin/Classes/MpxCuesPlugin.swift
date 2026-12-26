import AVFoundation
import mpx_core

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

/// Native side of mpx_cues: one method channel, which `AppleCueChannel` in
/// Dart describes.
public final class MpxCuesPlugin: NSObject, FlutterPlugin {
  private let samples = MpxSamples(
    make: MpxSystemSamplePlayer.init, mayPrepare: MpxSystemSamplePlayer.mayPrepare)
  private var observers: [NSObjectProtocol] = []
  private var output: Int64 = 0
  #if os(iOS)
    private let haptics = MpxHaptics()
  #endif

  public static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
      let messenger = registrar.messenger()
    #else
      let messenger = registrar.messenger
    #endif
    registrar.addMethodCallDelegate(
      MpxCuesPlugin(),
      channel: FlutterMethodChannel(name: "dev.mpx.cues", binaryMessenger: messenger))
  }

  override init() {
    super.init()
    let samples = samples
    // The arbiter stops what sounds before it turns the session off.
    output = MpxSoundOutputs.add(
      pause: { samples.interrupted() }, release: { samples.release() })
    #if os(iOS)
      observe(AVAudioSession.interruptionNotification) { note in
        let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
        if type == AVAudioSession.InterruptionType.began.rawValue { samples.interrupted() }
      }
      observe(AVAudioSession.mediaServicesWereLostNotification) { _ in samples.servicesLost() }
      observe(AVAudioSession.mediaServicesWereResetNotification) { _ in samples.servicesLost() }
    #endif
  }

  deinit { close() }

  public func detachFromEngine(for registrar: FlutterPluginRegistrar) { close() }

  private func close() {
    observers.forEach(NotificationCenter.default.removeObserver)
    observers = []
    MpxSoundOutputs.remove(output)
    samples.detach()
  }

  private func observe(_ name: Notification.Name, _ heard: @escaping (Notification) -> Void) {
    observers.append(
      NotificationCenter.default.addObserver(
        forName: name, object: nil, queue: nil, using: heard))
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let answer = { (value: Any?) in DispatchQueue.main.async { result(value) } }
    switch call.method {
    case "open":
      guard let file = call.arguments as? FlutterStandardTypedData else { return result(nil) }
      samples.open(file.data) { answer($0) }
    case "close":
      if let sample = call.arguments as? Int { samples.close(sample) }
      result(nil)
    case "play":
      guard let arguments = call.arguments as? [String: Any],
        let sample = arguments["sample"] as? Int, let voice = arguments["voice"] as? Int
      else { return result(false) }
      let volume = arguments["volume"] as? Double ?? 1
      samples.play(sample, voice: voice, volume: Float(volume)) { answer($0) }
    case "stop":
      if let voice = call.arguments as? Int { samples.stop(voice) }
      result(nil)
    #if os(iOS)
      case "prepareHaptic":
        (call.arguments as? [String])?.forEach(haptics.prepare)
        result(nil)
      case "haptic":
        for touch in call.arguments as? [[String: Any]] ?? [] {
          guard let name = touch["touch"] as? String else { continue }
          haptics.play(
            name, intensity: touch["intensity"] as? Double ?? 1, after: touch["after"] as? Int ?? 0)
        }
        result(nil)
    #endif
    default: result(FlutterMethodNotImplemented)
    }
  }
}
