import Foundation

/// Everything native that makes the app's sound, by an id Dart can name.
public enum MpxSoundOutputs {
  private struct Output {
    let pause: () -> Void
    let release: (() -> Void)?
  }

  private static let lock = NSLock()
  private static var outputs: [Int64: Output] = [:]
  private static var last: Int64 = 0

  /// Makes an output known and gives its id.
  ///
  /// `pause` silences it at once. It is called on the thread an event comes
  /// on, so it neither waits nor needs the main thread. `release` stops the
  /// output's engine before the session is turned off; it is called on the
  /// arbiter's queue and returns once the engine stands.
  public static func add(
    pause: @escaping () -> Void, release: (() -> Void)? = nil
  ) -> Int64 {
    lock.lock()
    defer { lock.unlock() }
    last += 1
    outputs[last] = Output(pause: pause, release: release)
    return last
  }

  /// Forgets an output.
  public static func remove(_ id: Int64) {
    lock.lock()
    outputs[id] = nil
    lock.unlock()
  }

  /// Pauses those of `ids` that are there and gives them back.
  static func pause(_ ids: [Int64]) -> [Int64] {
    guard !ids.isEmpty else { return [] }
    lock.lock()
    let there = ids.compactMap { id in outputs[id].map { (id, $0.pause) } }
    lock.unlock()
    for (_, pause) in there { pause() }
    return there.map(\.0)
  }

  static func release() {
    lock.lock()
    let all = outputs.values.compactMap(\.release)
    lock.unlock()
    for release in all { release() }
  }
}
