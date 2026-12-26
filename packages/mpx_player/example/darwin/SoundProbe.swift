import AVFoundation
import mpx_core

#if os(iOS)
  import Flutter
  import UIKit
#else
  import FlutterMacOS
#endif

/// The native side of `SoundProbe` (`package:mpx_core/testing.dart`), in this
/// example alone: what an arbiter's hand does, bare, with a clock on it.
///
/// The tone is made in the render callback and muted at the mixer, so the
/// whole output runs and nothing is heard. The time a frame leaves is the
/// time stamp the system gives the callback plus the output's latency.
final class SoundProbe {
  private static var shared: SoundProbe?

  static func register(messenger: FlutterBinaryMessenger) {
    shared = SoundProbe(messenger: messenger)
  }

  private let channel: FlutterMethodChannel

  /// Every session call runs here.
  private let calls = DispatchQueue(label: "dev.mpx.sound_probe", qos: .userInitiated)
  private let player = ProbePlayer()
  private var trip: ProbeTrip?
  private var observers: [NSObjectProtocol] = []

  /// The output the arbiter's hand can pause, and when it did.
  private var output: Int64 = 0
  private var outputPausedAt: Int64 = 0

  private init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dev.mpx.sound_probe", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
    #if os(iOS)
      let center = NotificationCenter.default
      // No queue: the block runs where the notification is posted.
      observers = [
        center.addObserver(
          forName: AVAudioSession.interruptionNotification, object: nil, queue: nil
        ) { [weak self] note in
          let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
          self?.heard("interruption", began: raw == AVAudioSession.InterruptionType.began.rawValue)
        },
        center.addObserver(
          forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil
        ) { [weak self] note in
          let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
          guard raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else {
            return
          }
          self?.heard("outputGone", began: true)
        },
      ]
    #endif
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "now":
      result(ProbeClock.now)
    case "apply":
      calls.async { [self] in
        let start = ProbeClock.now
        let given = apply(arguments)
        let answer: [String: Any] = [
          "given": given, "took": ProbeClock.now - start, "onMain": Thread.isMainThread,
        ]
        DispatchQueue.main.async { result(answer) }
      }
    case "play":
      calls.async { [self] in
        let started = player.start()
        player.sounds = true
        // Once it is really out, or the first trip measures the start.
        let limit = ProbeClock.now + 2_000_000
        while started, player.firstToneAt == 0, ProbeClock.now < limit { usleep(1000) }
        let fails = player.firstToneAt == 0
        DispatchQueue.main.async {
          result(fails ? FlutterError(code: "silent", message: "no output", details: nil) : nil)
        }
      }
    case "pause":
      player.sounds = false
      trip?.pausedAt = ProbeClock.now
      result(nil)
    case "provoke":
      provoke(arguments, result)
    case "sample":
      let askedAt = call.arguments as? Int64 ?? 0
      calls.async { [self] in
        guard player.start() else {
          return DispatchQueue.main.async {
            result(FlutterError(code: "silent", message: "no output", details: nil))
          }
        }
        player.startSample()
        while player.sampleAt == 0 { usleep(500) }
        let latency = player.sampleAt - askedAt
        // Over before the next one starts.
        usleep(60_000)
        DispatchQueue.main.async { result(latency) }
      }
    case "post":
      // As the system does it, to the hand that works in this app; with `stall`
      // into a main thread that is blocked for so many milliseconds.
      let stall = arguments["stall"] as? Int ?? 0
      DispatchQueue.global(qos: .userInitiated).asyncAfter(
        deadline: .now() + (stall > 0 ? 0.05 : 0)
      ) { [self] in
        postToHand(arguments)
        // Behind what the hand has just sent to Dart.
        DispatchQueue.main.async { result(nil) }
      }
      if stall > 0 { usleep(UInt32(stall) * 1000) }
    case "output":
      outputPausedAt = 0
      if output == 0 {
        output = MpxSoundOutputs.add(
          pause: { [weak self] in self?.outputPausedAt = ProbeClock.now },
          release: { [weak self] in self?.player.stop() })
      }
      result(output)
    case "outputPaused":
      result(outputPausedAt != 0)
    case "stalledTrip":
      outputPausedAt = 0
      var eventAt: Int64 = 0
      DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.05) {
        [self] in
        eventAt = ProbeClock.now
        postToHand(["event": "outputGone", "began": true])
      }
      usleep(300_000)
      result(outputPausedAt == 0 ? nil : outputPausedAt - eventAt)
    case "session":
      calls.async { [self] in
        let facts = sessionFacts()
        DispatchQueue.main.async { result(facts) }
      }
    case "refuseNext":
      #if os(iOS)
        SessionRefusal.arm()
      #endif
      result(nil)
    case "loseSession":
      calls.async {
        #if os(iOS)
          // What is left once the system's sound service came back.
          try? AVAudioSession.sharedInstance().setActive(false)
          try? AVAudioSession.sharedInstance().setCategory(.soloAmbient)
        #endif
        DispatchQueue.main.async { result(nil) }
      }
    case "platform":
      calls.async { [self] in
        let measured = platform()
        DispatchQueue.main.async { result(measured) }
      }
    case "dispose":
      calls.async { [self] in
        player.stop()
        #if os(iOS)
          try? AVAudioSession.sharedInstance().setActive(
            false, options: .notifyOthersOnDeactivation)
        #endif
        DispatchQueue.main.async { result(nil) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: Events

  private func provoke(_ arguments: [String: Any], _ result: @escaping FlutterResult) {
    guard let event = arguments["event"] as? String else { return result(nil) }
    let trip = ProbeTrip(event: event, natively: arguments["natively"] as? Bool ?? false)
    self.trip = trip
    if let waits = arguments["waits"] as? Int {
      DispatchQueue.main.asyncAfter(deadline: .now() + .microseconds(waits)) { [weak self] in
        guard self?.trip === trip, trip.eventAt == 0 else { return }
        self?.trip = nil
        result(nil)
      }
    } else {
      let after = arguments["after"] as? Int ?? 0
      DispatchQueue.global(qos: .userInitiated).asyncAfter(
        deadline: .now() + .microseconds(after)
      ) { [weak self] in self?.post(event) }
    }
    // A thread of its own waits for the end, so nothing measured waits for it.
    DispatchQueue.global(qos: .utility).async { [weak self] in
      while let self, self.trip === trip {
        if trip.pausedAt != 0, ProbeClock.now > trip.pausedAt + 150_000 {
          let silentAt = self.player.lastToneAt
          self.trip = nil
          DispatchQueue.main.async {
            // The observer hears a made-up event only through its end here.
            if !trip.natively, event == "interruption" {
              self.channel.invokeMethod("ended", arguments: event)
            }
            result([
              "event": event,
              "paused": trip.pausedAt - trip.eventAt,
              "silent": silentAt - trip.eventAt,
            ])
          }
          return
        }
        usleep(2000)
      }
    }
  }

  private func postToHand(_ arguments: [String: Any]) {
    let event = arguments["event"] as? String
    let center = NotificationCenter.default
    #if os(iOS)
      let began = arguments["began"] as? Bool ?? true
      switch event {
      case "interruption":
        typealias Kind = AVAudioSession.InterruptionType
        let options: AVAudioSession.InterruptionOptions =
          arguments["resumes"] as? Bool == false ? [] : .shouldResume
        center.post(
          name: AVAudioSession.interruptionNotification, object: nil,
          userInfo: [
            AVAudioSessionInterruptionTypeKey: (began ? Kind.began : Kind.ended).rawValue,
            AVAudioSessionInterruptionOptionKey: options.rawValue,
          ])
      case "outputGone": post("outputGone")
      case "servicesReset":
        center.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
      case "anotherApp":
        typealias Kind = AVAudioSession.SilenceSecondaryAudioHintType
        center.post(
          name: AVAudioSession.silenceSecondaryAudioHintNotification, object: nil,
          userInfo: [
            AVAudioSessionSilenceSecondaryAudioHintTypeKey: (began ? Kind.begin : Kind.end).rawValue
          ])
      default: break
      }
    #else
      if event == "outputGone" { center.post(name: .mpxSoundOutputGone, object: nil) }
    #endif
  }

  private func sessionFacts() -> [String: Any]? {
    #if os(iOS)
      let session = AVAudioSession.sharedInstance()
      let capture = AVCaptureSession()
      capture.mpxLeaveSoundToArbiter()
      return [
        "category": session.category.rawValue, "mode": session.mode.rawValue,
        "mixes": session.categoryOptions.contains(.mixWithOthers),
        "captureSetsIt": capture.automaticallyConfiguresApplicationAudioSession,
      ]
    #else
      return nil
    #endif
  }

  /// Tells of [event] as the system does, through the same observer on iOS.
  private func post(_ event: String) {
    #if os(iOS)
      if event == "interruption" {
        NotificationCenter.default.post(
          name: AVAudioSession.interruptionNotification, object: nil,
          userInfo: [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue
          ])
      } else {
        NotificationCenter.default.post(
          name: AVAudioSession.routeChangeNotification, object: nil,
          userInfo: [
            AVAudioSessionRouteChangeReasonKey:
              AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
          ])
      }
    #else
      heard(event, began: true)
    #endif
  }

  private func heard(_ event: String, began: Bool) {
    guard began, let trip, trip.event == event, trip.eventAt == 0 else { return }
    trip.eventAt = ProbeClock.now
    if trip.natively {
      player.sounds = false
      trip.pausedAt = ProbeClock.now
    } else {
      DispatchQueue.main.async { [channel] in
        channel.invokeMethod("began", arguments: event)
      }
    }
  }

  // MARK: The session

  private func apply(_ arguments: [String: Any]) -> Bool {
    #if os(iOS)
      let session = AVAudioSession.sharedInstance()
      do {
        if arguments["rest"] != nil {
          player.stop()
          try session.setActive(false, options: .notifyOthersOnDeactivation)
          try session.setCategory(.ambient)
          return true
        }
        let records = arguments["records"] as? Bool ?? false
        let mixes = arguments["stance"] as? String == "mix"
        var options: AVAudioSession.CategoryOptions = records ? [.defaultToSpeaker] : []
        if mixes { options.insert(.mixWithOthers) }
        try session.setCategory(records ? .playAndRecord : .playback, options: options)
        try session.setActive(true)
        return true
      } catch {
        return false
      }
    #else
      return true
    #endif
  }

  private func platform() -> [String: Any] {
    var facts: [String: String] = [
      "system": ProcessInfo.processInfo.operatingSystemVersionString,
      "output latency, ms": String(format: "%.2f", player.latency * 1000),
    ]
    var figures: [String: [Int64]] = [:]
    #if os(iOS)
      facts["device"] =
        ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"].map { "\($0), simulator" }
        ?? UIDevice.current.model
      facts["route"] = AVAudioSession.sharedInstance().currentRoute.outputs
        .map(\.portType.rawValue).joined(separator: ", ")
      measureActivation(&figures, &facts)
      measureSwitch(&figures, &facts)
      measureMixing(&figures, &facts)
    #else
      facts["session"] = "macOS has none"
    #endif
    return ["facts": facts, "figures": figures]
  }

  #if os(iOS)
    private typealias Setup = (
      name: String, category: AVAudioSession.Category, options: AVAudioSession.CategoryOptions
    )

    private static let setups: [Setup] = [
      ("ambient", .ambient, []),
      ("playback", .playback, []),
      ("playback, mixing", .playback, [.mixWithOthers]),
      ("playback, ducking", .playback, [.duckOthers]),
      ("play and record", .playAndRecord, [.defaultToSpeaker, .allowBluetoothHFP]),
    ]

    /// Each category from the queue and from the main thread, and how long the
    /// main thread stood still meanwhile.
    private func measureActivation(
      _ figures: inout [String: [Int64]], _ facts: inout [String: String]
    ) {
      let session = AVAudioSession.sharedInstance()
      player.stop()
      for onMain in [false, true] {
        for setup in Self.setups {
          var category: [Int64] = []
          var active: [Int64] = []
          var inactive: [Int64] = []
          var errors: Set<String> = []
          let round = {
            do {
              // From another category each time, or setting it costs nothing.
              try session.setCategory(setup.category == .ambient ? .playback : .ambient)
              let start = ProbeClock.now
              try session.setCategory(setup.category, options: setup.options)
              let set = ProbeClock.now
              try session.setActive(true)
              let on = ProbeClock.now
              try session.setActive(false, options: .notifyOthersOnDeactivation)
              category.append(set - start)
              active.append(on - set)
              inactive.append(ProbeClock.now - on)
            } catch {
              errors.insert("\(error)")
            }
          }
          let heartbeat = MainHeartbeat()
          for _ in 0..<10 {
            if onMain { DispatchQueue.main.sync(execute: round) } else { round() }
            usleep(30_000)
          }
          let name = "\(setup.name), \(onMain ? "main thread" : "own queue")"
          figures["\(name): category"] = category
          figures["\(name): active"] = active
          figures["\(name): not active"] = inactive
          figures["\(name): main thread stood still"] = [heartbeat.stop()]
          if !errors.isEmpty { facts["\(name): errors"] = errors.joined(separator: "; ") }
        }
      }
    }

    /// Playback to play and record and back while the tone sounds.
    private func measureSwitch(
      _ figures: inout [String: [Int64]], _ facts: inout [String: String]
    ) {
      let session = AVAudioSession.sharedInstance()
      do {
        try session.setCategory(.playback)
        try session.setActive(true)
      } catch {
        facts["switch"] = "\(error)"
        return
      }
      var stops = 0
      for _ in 0..<10 {
        for records in [true, false] {
          guard player.start() else {
            facts["switch"] = "no output"
            return
          }
          player.sounds = true
          usleep(150_000)
          player.longestGap = 0
          let start = ProbeClock.now
          do {
            try session.setCategory(
              records ? .playAndRecord : .playback,
              options: records ? [.defaultToSpeaker, .allowBluetoothHFP] : [])
          } catch {
            facts["switch"] = "\(error)"
          }
          let took = ProbeClock.now - start
          usleep(300_000)
          let name = records ? "playback to play and record" : "play and record to playback"
          figures["\(name), sounding: call", default: []].append(took)
          if player.isRunning {
            figures["\(name), sounding: longest hole in the tone", default: []]
              .append(player.longestGap)
          } else {
            stops += 1
          }
        }
      }
      facts["switches that stopped the engine"] = "\(stops) of 20"
      player.stop()
      try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Whether mixing can be turned on and off under an active session.
    private func measureMixing(
      _ figures: inout [String: [Int64]], _ facts: inout [String: String]
    ) {
      let session = AVAudioSession.sharedInstance()
      do {
        try session.setCategory(.playback)
        try session.setActive(true)
        facts["another app plays before mixing"] = "\(session.isOtherAudioPlaying)"
        for _ in 0..<10 {
          for mixes in [true, false] {
            let start = ProbeClock.now
            try session.setCategory(.playback, options: mixes ? [.mixWithOthers] : [])
            figures["mixing \(mixes ? "on" : "off"), still active: call", default: []]
              .append(ProbeClock.now - start)
            guard session.categoryOptions.contains(.mixWithOthers) == mixes else {
              facts["mixing without a deactivation"] = "accepted, not taken over"
              return
            }
          }
        }
        facts["mixing without a deactivation"] = "accepted and read back, 20 of 20"
        try session.setCategory(.playback, options: [.mixWithOthers])
        usleep(1_500_000)
        facts["another app plays 1.5 s after mixing on, still active"] =
          "\(session.isOtherAudioPlaying)"
        try session.setActive(false, options: .notifyOthersOnDeactivation)
        usleep(1_500_000)
        facts["another app plays 1.5 s after a deactivation"] = "\(session.isOtherAudioPlaying)"
      } catch {
        facts["mixing without a deactivation"] = "\(error)"
      }
    }
  #endif
}

#if os(iOS)
  /// Makes the system's session refuse to be turned on, once, as it does during
  /// a call: nothing an app can ask for makes the simulator refuse.
  private enum SessionRefusal {
    private static let lock = NSLock()
    private static var isArmed = false
    private static var isIn = false

    static func arm() {
      lock.lock()
      defer { lock.unlock() }
      isArmed = true
      guard !isIn else { return }
      isIn = true
      let name = NSSelectorFromString("setActive:withOptions:error:")
      guard let method = class_getInstanceMethod(AVAudioSession.self, name) else { return }
      typealias Failure = AutoreleasingUnsafeMutablePointer<NSError?>
      typealias Original = @convention(c) (AnyObject, Selector, Bool, UInt, Failure?) -> Bool
      let original = unsafeBitCast(method_getImplementation(method), to: Original.self)
      let refusing: @convention(block) (AnyObject, Bool, UInt, Failure?) -> Bool = {
        session, active, options, error in
        guard active, take() else { return original(session, name, active, options, error) }
        error?.pointee = NSError(
          domain: NSOSStatusErrorDomain,
          code: AVAudioSession.ErrorCode.insufficientPriority.rawValue)
        return false
      }
      method_setImplementation(method, imp_implementationWithBlock(refusing))
    }

    private static func take() -> Bool {
      lock.lock()
      defer { lock.unlock() }
      defer { isArmed = false }
      return isArmed
    }
  }
#endif

/// Microseconds of the clock the render callback is stamped with.
enum ProbeClock {
  private static let base: (Int64, Int64) = {
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    return (Int64(info.numer), Int64(info.denom))
  }()

  static var now: Int64 { microseconds(mach_absolute_time()) }

  static func microseconds(_ hostTime: UInt64) -> Int64 {
    Int64(hostTime) / 1000 * base.0 / base.1
      + Int64(hostTime) % 1000 * base.0 / base.1 / 1000
  }
}

/// One event and how it went. Each field is written by one thread, once.
private final class ProbeTrip {
  let event: String
  let natively: Bool
  var eventAt: Int64 = 0
  var pausedAt: Int64 = 0

  init(event: String, natively: Bool) {
    self.event = event
    self.natively = natively
  }
}

/// How long the main thread did not answer.
private final class MainHeartbeat {
  private let timer = DispatchSource.makeTimerSource(queue: .main)
  private var last = ProbeClock.now
  private var longest: Int64 = 0

  init() {
    timer.schedule(deadline: .now(), repeating: .milliseconds(1), leeway: .nanoseconds(0))
    timer.setEventHandler { [self] in
      let now = ProbeClock.now
      longest = max(longest, now - last)
      last = now
    }
    timer.resume()
  }

  /// Called off the main thread.
  func stop() -> Int64 {
    DispatchQueue.main.sync {
      timer.cancel()
      return longest
    }
  }
}

/// The tone and the sample, out of one render callback. The fields are whole
/// words written by one side and read by the other; a torn order would cost
/// one buffer of accuracy.
private final class ProbePlayer {
  private let engine = AVAudioEngine()
  private var source: AVAudioSourceNode?
  private let state = UnsafeMutablePointer<State>.allocate(capacity: 1)

  private struct State {
    var sounds = false
    var sampleLeft = 0
    var phase = 0.0
    var firstToneAt: Int64 = 0
    var lastToneAt: Int64 = 0
    var sampleAt: Int64 = 0
    var lastEnd: Int64 = 0
    var longestGap: Int64 = 0
    var latency: Int64 = 0
  }

  init() { state.initialize(to: State()) }

  var sounds: Bool {
    get { state.pointee.sounds }
    set {
      if newValue { state.pointee.firstToneAt = 0 }
      state.pointee.sounds = newValue
    }
  }
  var firstToneAt: Int64 { state.pointee.firstToneAt }
  /// When the last frame of the tone left.
  var lastToneAt: Int64 { state.pointee.lastToneAt }
  var sampleAt: Int64 { state.pointee.sampleAt }
  var longestGap: Int64 {
    get { state.pointee.longestGap }
    set { state.pointee.longestGap = newValue }
  }
  var isRunning: Bool { engine.isRunning }
  var latency: TimeInterval { engine.outputNode.presentationLatency }

  func startSample() {
    state.pointee.sampleAt = 0
    state.pointee.sampleLeft = 2400
  }

  func start() -> Bool {
    if engine.isRunning { return true }
    if source == nil {
      let state = state
      let rate = 48000.0
      let node = AVAudioSourceNode(
        format: AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
      ) { _, stamp, frames, buffers in
        let leaves = ProbeClock.microseconds(stamp.pointee.mHostTime) + state.pointee.latency
        let ends = leaves + Int64(Double(frames) / rate * 1_000_000)
        if state.pointee.lastEnd != 0 {
          state.pointee.longestGap = max(
            state.pointee.longestGap, leaves - state.pointee.lastEnd)
        }
        state.pointee.lastEnd = ends
        let sounds = state.pointee.sounds
        let sampled = min(state.pointee.sampleLeft, Int(frames))
        if sounds {
          if state.pointee.firstToneAt == 0 { state.pointee.firstToneAt = leaves }
          state.pointee.lastToneAt = ends
        }
        if sampled > 0 {
          if state.pointee.sampleAt == 0 { state.pointee.sampleAt = leaves }
          state.pointee.sampleLeft -= sampled
        }
        for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
          let out = buffer.mData!.assumingMemoryBound(to: Float.self)
          for frame in 0..<Int(frames) {
            state.pointee.phase += 440 * 2 * .pi / rate
            out[frame] = sounds || frame < sampled ? Float(sin(state.pointee.phase)) * 0.2 : 0
          }
        }
        return noErr
      }
      source = node
      engine.attach(node)
      engine.connect(node, to: engine.mainMixerNode, format: nil)
      // Nobody in the room is measured: it is rendered, not heard.
      engine.mainMixerNode.outputVolume = 0
    }
    state.pointee.lastEnd = 0
    do { try engine.start() } catch { return false }
    state.pointee.latency = Int64(latency * 1_000_000)
    return true
  }

  func stop() {
    state.pointee.sounds = false
    engine.stop()
  }
}
