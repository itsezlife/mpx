import Foundation

/// A player's volume and its way to a new one, evenly over a time and off the
/// main thread, so it goes on while that one is busy.
final class MpxVolume {
  private let apply: (Float) -> Void
  private let queue = DispatchQueue(label: "dev.mpx.player.volume", qos: .userInteractive)
  private let lock = NSLock()
  private var from: Float
  private var aim: Float
  private var start: DispatchTime = .now()
  private var length: TimeInterval = 0
  private var timer: DispatchSourceTimer?

  /// Finer than a level's step can be heard.
  private static let step: TimeInterval = 0.01

  /// `apply` is told each level, on any thread, one after another.
  init(_ level: Float, apply: @escaping (Float) -> Void) {
    from = level
    aim = level
    self.apply = apply
    apply(level)
  }

  deinit { timer?.cancel() }

  /// Sets off from the level reached.
  func go(to level: Float, over time: TimeInterval) {
    lock.lock()
    defer { lock.unlock() }
    from = reached
    aim = level
    start = .now()
    length = time
    timer?.cancel()
    timer = nil
    apply(reached)
    if time <= 0 { return }
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now() + Self.step, repeating: Self.step)
    timer.setEventHandler { [weak self, weak timer] in
      if let timer { self?.tick(of: timer) }
    }
    self.timer = timer
    timer.resume()
  }

  private func tick(of ticking: DispatchSourceTimer) {
    lock.lock()
    defer { lock.unlock() }
    guard timer === ticking else { return }
    let isThere = passed >= length
    apply(isThere ? aim : reached)
    if isThere {
      ticking.cancel()
      timer = nil
    }
  }

  private var passed: TimeInterval {
    TimeInterval(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9
  }

  private var reached: Float {
    let passed = passed
    return passed >= length ? aim : from + (aim - from) * Float(passed / length)
  }
}
