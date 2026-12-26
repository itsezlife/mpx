import Foundation

/// The hand as `AppleSoundHands` in Dart speaks to it, without the engine's
/// types: the plugin passes on what the method channel brings. One hand works
/// at a time, the one opened last.
///
/// Called on the main thread; `tell` and the answers are given there.
@objc public final class MpxSoundChannel: NSObject {
  private let tell: (String, [String: Any]) -> Void
  private var id = 0
  private var hand: MpxSoundHand?
  private var system: MpxSoundSystem?

  @objc public init(tell: @escaping (String, [String: Any]) -> Void) {
    self.tell = tell
  }

  /// Does what `method` says and answers once. False for a method it does not
  /// have, which it leaves unanswered.
  @objc public func handle(
    _ method: String, arguments: [String: Any], answer: @escaping (Any?) -> Void
  ) -> Bool {
    let caller = arguments["hand"] as? Int ?? 0
    switch method {
    case "open":
      open(caller)
      answer(nil)
    case "close":
      if caller == id { close() }
      answer(nil)
    case "arm":
      let pauses = arguments["pauses"] as? [String: [NSNumber]] ?? [:]
      if caller == id { hand?.arm(pauses.mapValues { $0.map(\.int64Value) }) }
      answer(nil)
    case "apply":
      guard caller == id, let hand else {
        answer(false)
        return true
      }
      system?.watchNear(arguments["near"] as? Bool ?? false)
      hand.apply(
        active: arguments["active"] as? Bool ?? false, setup: Self.setup(arguments)
      ) { given in DispatchQueue.main.async { answer(given) } }
    default: return false
    }
    return true
  }

  /// The engine goes away.
  @objc public func detach() { close() }

  private func open(_ caller: Int) {
    close()
    id = caller
    // On the main thread only for the hop to Dart; what an event sets off here
    // is done by then.
    let send = { [weak self] (method: String, arguments: [String: Any]) in
      DispatchQueue.main.async {
        guard let self, self.id == caller else { return }
        self.tell(method, arguments.merging(["hand": caller]) { $1 })
      }
    }
    let hand = MpxSoundHand(session: MpxSoundSystem.session()) { signal in
      switch signal {
      case .began(let event, let paused):
        send("event", ["event": event, "began": true, "paused": paused])
      case .ended(let event):
        send("event", ["event": event, "began": false, "paused": [Int64]()])
      case .headset(let connected): send("headset", ["on": connected])
      }
    }
    self.hand = hand
    system = MpxSoundSystem(hand) { send("near", ["on": $0]) }
  }

  private func close() {
    system?.close()
    system = nil
    hand?.close()
    hand = nil
    id = 0
  }

  private static func setup(_ arguments: [String: Any]) -> MpxSoundSetup? {
    guard let category = arguments["category"] as? String else { return nil }
    var input = MpxSoundInput.system
    if let uid = arguments["inputId"] as? String {
      input = .port(uid)
    } else if arguments["headsetInput"] as? Bool == true {
      input = .headset
    }
    return MpxSoundSetup(
      category: category, mode: arguments["mode"] as? String ?? "standard",
      options: Set(arguments["options"] as? [String] ?? []),
      prefersSpeaker: arguments["speaker"] as? Bool ?? false, input: input)
  }
}
