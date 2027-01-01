import Foundation

/// The languages of the keyboards as `ChannelKeyboardSource` in Dart asks for
/// them, without the engine's types. Everything is on the main thread.
@objc public final class MpxKeyboardChannel: NSObject {
  public typealias Tell = () -> Void

  private let tell: Tell
  private var watched: [(center: NotificationCenter, token: NSObjectProtocol)] = []

  @objc public init(tell: @escaping Tell) {
    self.tell = tell
  }

  /// Does what `method` says and answers once. False for a method it does not
  /// have, which it leaves unanswered.
  @objc public func handle(_ method: String, answer: (Any?) -> Void) -> Bool {
    switch method {
    case "read":
      watch()
      answer([
        "current": (MpxKeyboards.current as Any?) ?? NSNull(),
        "all": MpxKeyboards.all,
      ])
    case "close":
      detach()
      answer(nil)
    default: return false
    }
    return true
  }

  /// The engine goes away, or nobody asks any more.
  @objc public func detach() {
    for (center, token) in watched { center.removeObserver(token) }
    watched = []
  }

  private func watch() {
    guard watched.isEmpty else { return }
    watched = MpxKeyboards.changes.map { center, name in
      let token = center.addObserver(forName: name, object: nil, queue: .main) {
        [weak self] _ in self?.tell()
      }
      return (center, token)
    }
  }
}
