import AVFoundation
import CoreAudio
import Foundation

/// A microphone a check speaks into.
final class SpokenSource: MicrophoneSource {
  var refusal: CaptureError?
  /// What the device still holds as it is stopped.
  var tail: [Float] = []
  private(set) var starts = 0
  private(set) var stops = 0
  private var queue: DispatchQueue!
  private var sound: (([Float]) -> Void)?
  private var lost: (() -> Void)?

  func start(
    on queue: DispatchQueue, sound: @escaping ([Float]) -> Void, lost: @escaping () -> Void
  ) throws {
    if let refusal { throw refusal }
    starts += 1
    (self.queue, self.sound, self.lost) = (queue, sound, lost)
  }

  func stop() {
    stops += 1
    if !tail.isEmpty { sound?(tail) }
  }

  func speak(_ samples: [Float]) { queue.sync { sound?(samples) } }
  func lose() { queue.sync { lost?() } }
}

/// What a microphone answered and told, in order.
final class MicrophoneLog {
  private let lock = NSLock()
  private var entries: [String] = []
  private(set) var samples: [Float] = []

  func add(_ entry: String) {
    lock.lock()
    entries.append(entry)
    lock.unlock()
  }

  func add(_ event: MicrophoneEvent) {
    switch event {
    case .sound(let block):
      lock.lock()
      samples += block
      lock.unlock()
      add("sound \(block.count)")
    case .lost: add("lost")
    }
  }

  var all: [String] {
    lock.lock()
    defer { lock.unlock() }
    return entries
  }

  func expect(_ wanted: [String], _ step: String) throws {
    let all = all
    if all != wanted { throw Failed(message: "\(step): \(all), not \(wanted)") }
  }
}

struct MicrophoneChecks {
  let log = MicrophoneLog()
  let source = SpokenSource()

  private func make() -> Microphone {
    let log = log, source = source
    return Microphone(source: { source }, tell: log.add)
  }

  private func open(_ microphone: Microphone) {
    let log = log
    microphone.open { error in log.add(error == nil ? "open" : "refused \(error!.code)") }
    microphone.settle()
  }

  private func close(_ microphone: Microphone) {
    let log = log, source = source
    microphone.close { log.add("closed, \(source.stops) stops") }
    microphone.settle()
  }

  func opens() throws {
    let microphone = make()
    open(microphone)
    try log.expect([], "before any sound")
    source.speak([Float](repeating: 0.5, count: 500))
    try log.expect(["open"], "at the first sound")
    source.speak([Float](repeating: 0.5, count: 1500))
    try log.expect(["open", "sound 960", "sound 960"], "in blocks of 20 ms")
    close(microphone)
  }

  func closes() throws {
    let microphone = make()
    open(microphone)
    source.speak([Float](repeating: 0.5, count: 1000))
    source.tail = [0.25, 2, -2]
    close(microphone)
    try log.expect(["open", "sound 960", "sound 43", "closed, 1 stops"], "the rest comes first")
    try expect(log.samples.suffix(3) == [0.25, 1, -1], "not within -1 to 1")
    close(microphone)
    try expect(source.stops == 1, "stopped twice")
    try expect(log.all.last == "closed, 1 stops" && log.all.count == 5, "no second answer")
    source.speak([1])
    try expect(log.all.count == 5, "heard after its end")
  }

  func isLost() throws {
    let microphone = make()
    open(microphone)
    source.speak([Float](repeating: 0.5, count: 10))
    source.lose()
    source.lose()
    try log.expect(["open", "sound 10", "lost"], "told once, after the sound")
    try expect(source.stops == 1, "the device is not free")
    close(microphone)
    try expect(source.stops == 1, "stopped twice")
  }

  func isRefused() throws {
    source.refusal = .failed("taken")
    let microphone = make()
    open(microphone)
    try log.expect(["refused failed"], "one that does not start")
    close(microphone)
    try log.expect(["refused failed", "closed, 0 stops"], "and is closed")
  }

  /// Taken back, or lost, before anything was heard.
  func neverHeard() throws {
    let taken = make()
    open(taken)
    close(taken)
    try log.expect(["refused failed", "closed, 1 stops"], "closed as it opens")
    let other = MicrophoneChecks()
    let lost = other.make()
    other.open(lost)
    other.source.lose()
    try other.log.expect(["refused failed"], "lost as it opens")
  }

  /// Half a tone of 440 Hz at `rate`.
  private func tone(_ rate: Double, _ count: Int) -> [Float] {
    (0..<count).map { index in
      let angle: Double = Double(index) / rate * 2 * Double.pi * 440
      return Float(sin(angle)) / 2
    }
  }

  /// A tone at the rates devices have, in blocks of no round length, comes out
  /// as the same tone at 48000.
  func converts() throws {
    let wanted = tone(48000, 48000)
    for rate in [8000.0, 16000, 24000, 44100, 96000] {
      let converter = try MicrophoneRate(from: rate)
      let given = tone(rate, Int(rate))
      var out: [Float] = []
      for at in stride(from: 0, to: given.count, by: 441) {
        out += converter.add(Array(given[at..<min(at + 441, given.count)]))
      }
      out += converter.finish()
      try expect(abs(out.count - 48000) < 100, "\(rate): \(out.count) samples a second")
      // Away from the ends, at the best shift: a converter may be some samples
      // late.
      var apart = Float.infinity
      for shift in -60...60 {
        var worst: Float = 0
        for index in 4000..<44000 { worst = max(worst, abs(out[index + shift] - wanted[index])) }
        apart = min(apart, worst)
      }
      try expect(apart < 0.03, "\(rate): up to \(apart) from the tone")
    }
  }

  func ring() throws {
    let ring = SoundRing(capacity: 8)
    func write(_ samples: [Float]) -> Bool {
      samples.withUnsafeBufferPointer { ring.write($0.baseAddress!, $0.count) }
    }
    try expect(ring.read().isEmpty, "not empty")
    for round in 0..<5 {
      let samples = (0..<5).map { Float(round * 10 + $0) }
      try expect(write(samples), "no room")
      try expect(ring.read() == samples, "round \(round)")
    }
    try expect(write([1, 2, 3, 4, 5]), "no room")
    try expect(!write([6, 7, 8, 9]), "wrote over what was not read")
    try expect(write([6, 7, 8]), "no room for three")
    try expect(ring.read() == [1, 2, 3, 4, 5, 6, 7, 8], "not whole")
  }

  /// Silence takes the time sound takes, and ends when the device it stands
  /// for goes away.
  func silent() throws {
    let device = try ExtraDevice()
    let log = log
    let microphone = Microphone(source: { SilentMicrophone(device: ExtraDevice.uid) }, tell: log.add)
    microphone.open { log.add($0 == nil ? "open" : "refused") }
    Thread.sleep(forTimeInterval: 0.3)
    microphone.settle()
    let count = log.samples.count
    try expect((9600...16800).contains(count), "\(count) samples in 300 ms")
    try expect(log.all.last != "lost", "lost too early")
    device.remove()
    let limit = Date().addingTimeInterval(2)
    while log.all.last != "lost", Date() < limit { Thread.sleep(forTimeInterval: 0.01) }
    try expect(log.all.last == "lost", "the device went away: \(log.all.suffix(2))")
  }
}

/// A device that is only there for a check, in this process alone. It has no
/// microphone, so nobody is asked.
final class ExtraDevice {
  static let uid = "dev.mpx.extra-device"
  private var id = AudioObjectID(kAudioObjectUnknown)

  init() throws {
    let status = AudioHardwareCreateAggregateDevice(
      [
        kAudioAggregateDeviceUIDKey: Self.uid, kAudioAggregateDeviceNameKey: Self.uid,
        kAudioAggregateDeviceIsPrivateKey: 1,
      ] as CFDictionary, &id)
    try expect(status == noErr, "no extra device: \(status)")
  }

  func remove() { AudioHardwareDestroyAggregateDevice(id) }
}
