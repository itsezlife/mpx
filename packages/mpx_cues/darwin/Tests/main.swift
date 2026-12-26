// What the tests in Dart run of the Swift side, on a Mac, without an app:
// `test/support/swift_checks.dart` compiles it together with Classes.
import Foundation

struct Failed: Error { let message: String }

func expect(_ holds: Bool, _ message: @autoclosure () -> String) throws {
  if !holds { throw Failed(message: message()) }
}

/// A player that sounds until the check ends it.
final class FakePlayer: MpxSamplePlayer {
  var volume: Float = 1
  var onEnd: (() -> Void)?
  let starts: Bool
  private(set) var isSounding = false
  private(set) var plays = 0
  private(set) var prepared = 0
  private(set) var calledOnMain = false

  init(starts: Bool) { self.starts = starts }

  private func note() { if Thread.isMainThread { calledOnMain = true } }

  func prepare() {
    note()
    prepared += 1
  }

  func play() -> Bool {
    note()
    plays += 1
    isSounding = starts
    return starts
  }

  func fadeOut(_ seconds: TimeInterval) { note() }

  func stop() {
    note()
    isSounding = false
  }

  /// The end the system tells of, on the main thread.
  func finish() {
    isSounding = false
    onEnd?()
  }
}

/// The samples over fake players, and what came of the voices.
final class Stage {
  private(set) var players: [FakePlayer] = []
  private(set) var ends: [Int: [Bool]] = [:]
  private let lock = NSLock()
  private(set) var samples: MpxSamples!

  init(starts: Bool = true, mayPrepare: Bool = true) {
    samples = MpxSamples(
      make: { [unowned self] file in
        guard file.first == 1 else { return nil }
        let player = FakePlayer(starts: starts)
        self.lock.lock()
        self.players.append(player)
        self.lock.unlock()
        return player
      }, mayPrepare: { mayPrepare })
  }

  /// Opens a file; nil when it cannot be read.
  func open(_ file: Data = Data([1])) -> Int? {
    var opened: Int?
    let done = DispatchSemaphore(value: 0)
    samples.open(file) {
      opened = $0
      done.signal()
    }
    done.wait()
    return opened
  }

  func play(_ sample: Int, voice: Int, volume: Float = 0.5) {
    samples.play(sample, voice: voice, volume: volume) { heard in
      self.lock.lock()
      self.ends[voice, default: []].append(heard)
      self.lock.unlock()
    }
  }

  /// Waits for everything asked for so far, fades included.
  func settle() {
    samples.settle()
    Thread.sleep(forTimeInterval: 0.05)
    samples.settle()
  }

  func end(_ voice: Int) -> [Bool] {
    lock.lock()
    defer { lock.unlock() }
    return ends[voice] ?? []
  }
}

let checks: [String: () throws -> Void] = [
  "prepared": {
    let stage = Stage()
    let sample = stage.open()!
    stage.settle()
    try expect(stage.players.map(\.prepared) == [1], "a player is ready before the first play")
    stage.play(sample, voice: 1, volume: 0.25)
    stage.settle()
    try expect(stage.players[0].plays == 1, "the one that was ready plays")
    try expect(stage.players[0].volume == 0.25, "at its volume")
    try expect(!stage.players.contains(where: \.calledOnMain), "never on the main thread")
  },
  "not prepared": {
    let stage = Stage(mayPrepare: false)
    let sample = stage.open()!
    stage.play(sample, voice: 1)
    stage.settle()
    try expect(stage.players.allSatisfy { $0.prepared == 0 }, "nothing is prepared")
    try expect(stage.players[0].isSounding, "it sounds all the same")
  },
  "voices": {
    let stage = Stage()
    let sample = stage.open()!
    stage.play(sample, voice: 1)
    stage.play(sample, voice: 2)
    stage.settle()
    try expect(stage.players.filter(\.isSounding).count == 2, "both sound")
    let made = stage.players.count
    stage.players.forEach { if $0.isSounding { $0.finish() } }
    stage.settle()
    try expect(stage.end(1) == [true] && stage.end(2) == [true], "both end")
    for voice in 3...6 {
      stage.play(sample, voice: voice)
      stage.settle()
      stage.players.forEach { if $0.isSounding { $0.finish() } }
      stage.settle()
      try expect(stage.end(voice) == [true], "voice \(voice) ends")
    }
    try expect(stage.players.count == made, "\(stage.players.count) players, not \(made)")
  },
  "broken": {
    let stage = Stage()
    try expect(stage.open(Data([0])) == nil, "it is not open")
    try expect(stage.open(Data()) == nil, "nor an empty one")
    stage.play(7, voice: 1)
    stage.settle()
    try expect(stage.end(1) == [false], "what is not open makes no sound")
  },
  "refused": {
    let stage = Stage(starts: false)
    let sample = stage.open()!
    stage.play(sample, voice: 1)
    stage.settle()
    try expect(stage.end(1) == [false], "told as no sound: \(stage.end(1))")
  },
  "stopped": {
    let stage = Stage()
    let sample = stage.open()!
    stage.play(sample, voice: 1)
    stage.samples.stop(1)
    stage.samples.stop(1)
    stage.samples.stop(99)
    stage.settle()
    try expect(stage.end(1) == [true], "it ends once: \(stage.end(1))")
    try expect(!stage.players.contains(where: \.isSounding), "and is silent")
    stage.players.forEach { $0.finish() }
    stage.settle()
    try expect(stage.end(1) == [true], "a late end is nobody's")
  },
  "closed": {
    let stage = Stage()
    let sample = stage.open()!
    stage.play(sample, voice: 1)
    stage.samples.close(sample)
    stage.play(sample, voice: 2)
    stage.settle()
    try expect(stage.end(2) == [false], "a closed one makes no sound")
    try expect(stage.end(1).isEmpty, "the voice from before goes on")
    stage.players.first(where: \.isSounding)!.finish()
    stage.settle()
    try expect(stage.end(1) == [true], "to its end")
  },
  "interrupted": {
    let stage = Stage()
    let sample = stage.open()!
    stage.play(sample, voice: 1)
    stage.play(sample, voice: 2)
    stage.samples.interrupted()
    stage.settle()
    try expect(stage.end(1) == [true] && stage.end(2) == [true], "they were heard, and are over")
    try expect(!stage.players.contains(where: \.isSounding), "nothing comes back by itself")
    stage.play(sample, voice: 3)
    stage.settle()
    try expect(stage.players.filter(\.isSounding).count == 1, "a later one sounds")
  },
  "lost": {
    let stage = Stage()
    let sample = stage.open()!
    stage.play(sample, voice: 1)
    stage.settle()
    let before = stage.players
    let plays = before.map(\.plays)
    stage.samples.servicesLost()
    stage.settle()
    try expect(stage.end(1) == [true], "what sounded is over")
    stage.play(sample, voice: 2)
    stage.settle()
    try expect(before.map(\.plays) == plays, "no player of before plays")
    try expect(stage.players.contains(where: \.isSounding), "a new one does")
  },
  "released": {
    let stage = Stage()
    let sample = stage.open()!
    stage.play(sample, voice: 1)
    let queue = DispatchQueue(label: "the arbiter's")
    queue.sync { stage.samples.release() }
    try expect(!stage.players.contains(where: \.isSounding), "all stand when it returns")
    stage.settle()
    try expect(stage.end(1) == [true], "and are over")
    stage.play(sample, voice: 2)
    stage.settle()
    try expect(stage.players.contains(where: \.isSounding), "a sample at rest sounds")
  },
  "detached": {
    let stage = Stage()
    let sample = stage.open()!
    stage.play(sample, voice: 1)
    stage.samples.detach()
    stage.play(sample, voice: 2)
    stage.settle()
    try expect(!stage.players.contains(where: \.isSounding), "nothing sounds")
    try expect(stage.end(1) == [true] && stage.end(2) == [false], "every voice is over")
  },
]

let name = CommandLine.arguments[1]
do {
  guard let check = checks[name] else { throw Failed(message: "no check \(name)") }
  try check()
} catch let failed as Failed {
  print(failed.message)
  exit(1)
}
