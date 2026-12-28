import AVFoundation
import ObjectiveC

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

/// What the integration tests of this example ask the platform: the app's
/// audio session, made-up events, and when a sample's first frame left the
/// output. In this example alone.
final class CueProbe {
  private static var shared: CueProbe?

  /// The player that started last, while it is there, and when.
  fileprivate static weak var started: AVAudioPlayer?
  fileprivate static var startedAt: Int64 = 0
  fileprivate static let lock = NSLock()

  private let channel: FlutterMethodChannel
  private let queue = DispatchQueue(label: "dev.mpx.cues_probe", qos: .userInitiated)

  static func register(messenger: FlutterBinaryMessenger) {
    if let play = class_getInstanceMethod(AVAudioPlayer.self, #selector(AVAudioPlayer.play as (AVAudioPlayer) -> () -> Bool)),
      let watched = class_getInstanceMethod(AVAudioPlayer.self, #selector(AVAudioPlayer.probePlay))
    {
      method_exchangeImplementations(play, watched)
    }
    shared = CueProbe(messenger)
  }

  private init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dev.mpx.cues_probe", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
  }

  fileprivate static var now: Int64 { Int64(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000) }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "now": result(Self.now)
    case "sample":
      let askedAt = call.arguments as? Int64 ?? 0
      queue.async {
        let latency = Self.firstFrame(after: askedAt).map { $0 - askedAt }
        DispatchQueue.main.async { result(latency) }
      }
    #if os(iOS)
      case "session":
        queue.async {
          let session = AVAudioSession.sharedInstance()
          let answer: [String: Any] = [
            "category": session.category.rawValue,
            "allowsHaptics": session.allowHapticsAndSystemSoundsDuringRecording,
          ]
          DispatchQueue.main.async { result(answer) }
        }
      case "loseServices":
        // As the system does it: the app's session is as new, and it is told.
        queue.async {
          let center = NotificationCenter.default
          let session = AVAudioSession.sharedInstance()
          center.post(name: AVAudioSession.mediaServicesWereLostNotification, object: session)
          try? session.setCategory(.soloAmbient)
          center.post(name: AVAudioSession.mediaServicesWereResetNotification, object: session)
          DispatchQueue.main.async { result(nil) }
        }
      case "interrupt":
        queue.async {
          NotificationCenter.default.post(
            name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
            userInfo: [
              AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue
            ])
          DispatchQueue.main.async { result(nil) }
        }
    #endif
    default: result(FlutterMethodNotImplemented)
    }
  }

  /// When the first frame of the sample asked for left the output, or nil
  /// after half a second without one: when the player says how far it is, less
  /// that, plus what the output still holds back.
  private static func firstFrame(after askedAt: Int64) -> Int64? {
    let deadline = now + 500_000
    while now < deadline {
      lock.lock()
      let (started, startedAt) = (started, startedAt)
      lock.unlock()
      if let started, startedAt >= askedAt {
        let before = now
        let played = started.currentTime
        if played > 0, now - before < 500 {
          return before - Int64(played * 1e6) + Int64(outputLatency * 1e6)
        }
      }
      usleep(500)
    }
    return nil
  }

  private static let outputLatency: Double = {
    #if os(iOS)
      return AVAudioSession.sharedInstance().outputLatency
    #else
      let engine = AVAudioEngine()
      // The node goes with its engine.
      return withExtendedLifetime(engine) { engine.outputNode.presentationLatency }
    #endif
  }()
}

extension AVAudioPlayer {
  @objc fileprivate func probePlay() -> Bool {
    let at = CueProbe.now
    // The original: the two are exchanged.
    let starts = probePlay()
    if starts {
      CueProbe.lock.lock()
      CueProbe.started = self
      CueProbe.startedAt = at
      CueProbe.lock.unlock()
    }
    return starts
  }
}
