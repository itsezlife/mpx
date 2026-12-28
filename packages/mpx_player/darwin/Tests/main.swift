// What `test/apple/volume_checks_test.dart` runs of the Swift side, on a Mac,
// without an app.
import Foundation

struct Failed: Error { let message: String }

func expect(_ holds: Bool, _ message: @autoclosure () -> String) throws {
  if !holds { throw Failed(message: message()) }
}

/// Keeps the levels a volume set.
final class Levels {
  private let lock = NSLock()
  private var kept: [Float] = []
  private(set) var onMain = 0

  func add(_ level: Float) {
    lock.lock()
    if Thread.isMainThread { onMain += 1 }
    kept.append(level)
    lock.unlock()
  }

  var all: [Float] {
    lock.lock()
    defer { lock.unlock() }
    return kept
  }
}

let checks: [String: () throws -> Void] = [
  "way": {
    let levels = Levels()
    let volume = MpxVolume(1) { levels.add($0) }
    volume.go(to: 0, over: 0.2)
    // The main thread stands still meanwhile.
    Thread.sleep(forTimeInterval: 0.1)
    let half = levels.all.last ?? -1
    try expect(half > 0.2 && half < 0.8, "half way at \(half)")
    Thread.sleep(forTimeInterval: 0.3)
    try expect(levels.all.last == 0, "ends at \(String(describing: levels.all.last))")
    try expect(levels.all == levels.all.sorted(by: >), "not even: \(levels.all)")
    // The level it is made with and the one it sets off from.
    try expect(levels.onMain == 2, "went on the main thread")
    let count = levels.all.count
    Thread.sleep(forTimeInterval: 0.1)
    try expect(levels.all.count == count, "goes on after its aim")
  },
  "taken over": {
    let levels = Levels()
    let volume = MpxVolume(1) { levels.add($0) }
    volume.go(to: 0, over: 0.2)
    Thread.sleep(forTimeInterval: 0.1)
    let reached = levels.all.last ?? -1
    volume.go(to: 1, over: 0.2)
    let next = levels.all.last ?? -1
    try expect(abs(next - reached) < 0.2, "jumped from \(reached) to \(next)")
    volume.go(to: 0.3, over: 0)
    try expect(levels.all.last == 0.3, "not at once: \(levels.all)")
    Thread.sleep(forTimeInterval: 0.1)
    try expect(levels.all.last == 0.3, "the older way goes on")
  },
]

do {
  let name = CommandLine.arguments.dropFirst().first ?? ""
  guard let check = checks[name] else { throw Failed(message: "no check \(name)") }
  try check()
} catch {
  print(error)
  exit(1)
}
