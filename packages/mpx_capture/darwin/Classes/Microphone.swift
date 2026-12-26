import AVFoundation

/// Where a microphone's sound comes from.
protocol MicrophoneSource: AnyObject {
  /// Starts, on `queue`, and calls back there: `sound` with one channel at
  /// `Microphone.rate`, `lost` when the device goes away by itself.
  func start(
    on queue: DispatchQueue, sound: @escaping ([Float]) -> Void, lost: @escaping () -> Void
  ) throws

  /// Gives what was heard and not told yet, and returns once the device is
  /// free. On the queue.
  func stop()
}

/// What an open microphone tells.
enum MicrophoneEvent {
  case sound([Float])
  case lost
}

/// One opening of a microphone. It works on a queue of its own, so that a
/// device that does not answer holds up neither the app nor the next opening.
final class Microphone {
  static let rate = 48_000.0
  /// 20 ms, as the encoder takes them.
  static let blockLength = 960

  private let queue = DispatchQueue(label: "dev.mpx.capture.microphone", qos: .userInitiated)
  private let make: () -> MicrophoneSource
  private let tell: (MicrophoneEvent) -> Void

  // On the queue.
  private var source: MicrophoneSource?
  private var opening: ((CaptureError?) -> Void)?
  private var rest: [Float] = []
  private var isOver = false

  /// `make` is called on the queue, `tell` too.
  init(
    source make: @escaping () -> MicrophoneSource, tell: @escaping (MicrophoneEvent) -> Void
  ) {
    self.make = make
    self.tell = tell
  }

  /// Answers once, when the first sound is there or cannot come.
  func open(_ done: @escaping (CaptureError?) -> Void) {
    queue.async { [self] in
      guard !isOver, source == nil else { return done(.failed("the microphone is closed")) }
      let source = make()
      do {
        try source.start(
          on: queue, sound: { [weak self] in self?.heard($0) }, lost: { [weak self] in self?.lost() })
      } catch {
        isOver = true
        return done(CaptureError.wrap(error))
      }
      self.source = source
      opening = done
    }
  }

  /// Answers when the device is free, after the last sound was told.
  func close(_ done: @escaping () -> Void) {
    queue.async { [self] in
      end()
      done()
    }
  }

  /// Waits for everything asked for so far.
  func settle() { queue.sync {} }

  private func heard(_ samples: [Float]) {
    guard !isOver, !samples.isEmpty else { return }
    answer(nil)
    rest += samples.map { min(max($0, -1), 1) }
    var told = 0
    while rest.count - told >= Self.blockLength {
      tell(.sound(Array(rest[told..<told + Self.blockLength])))
      told += Self.blockLength
    }
    rest.removeFirst(told)
  }

  private func lost() {
    guard !isOver else { return }
    let wasOpen = opening == nil
    end()
    if wasOpen { tell(.lost) }
  }

  private func end() {
    guard !isOver else { return }
    // One that was not heard yet never opened.
    let wasOpen = opening == nil
    if !wasOpen {
      isOver = true
      answer(.failed("the microphone went away as it opened"))
    }
    source?.stop()
    source = nil
    isOver = true
    if wasOpen, !rest.isEmpty { tell(.sound(rest)) }
    rest = []
  }

  private func answer(_ error: CaptureError?) {
    let done = opening
    opening = nil
    done?(error)
  }
}

/// Brings one channel from a device's rate to `Microphone.rate`.
final class MicrophoneRate {
  private let converter: AVAudioConverter
  private let from: AVAudioFormat
  private let to: AVAudioFormat

  init(from rate: Double) throws {
    guard rate > 0,
      let from = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
      let to = AVAudioFormat(standardFormatWithSampleRate: Microphone.rate, channels: 1),
      let converter = AVAudioConverter(from: from, to: to)
    else { throw CaptureError.failed("no way from \(rate) samples a second") }
    (self.from, self.to, self.converter) = (from, to, converter)
  }

  func add(_ samples: [Float]) -> [Float] { samples.isEmpty ? [] : convert(samples) }

  /// What is still on its way through.
  func finish() -> [Float] { convert(nil) }

  /// Without samples it is the end.
  private func convert(_ samples: [Float]?) -> [Float] {
    var input: AVAudioPCMBuffer?
    if let samples {
      let count = AVAudioFrameCount(samples.count)
      guard let buffer = AVAudioPCMBuffer(pcmFormat: from, frameCapacity: count) else { return [] }
      buffer.frameLength = count
      samples.withUnsafeBufferPointer {
        buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count)
      }
      input = buffer
    }
    var result: [Float] = []
    guard let output = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: 4096) else { return [] }
    while true {
      let status = converter.convert(to: output, error: nil) { _, status in
        if let given = input {
          input = nil
          status.pointee = .haveData
          return given
        }
        status.pointee = samples == nil ? .endOfStream : .noDataNow
        return nil
      }
      result += UnsafeBufferPointer(
        start: output.floatChannelData![0], count: Int(output.frameLength))
      if status != .haveData { return result }
    }
  }
}

/// Sound on its way from the device's thread, which may neither wait nor
/// allocate, to a queue. One thread writes and one reads.
///
/// The lock guards two numbers, never a copy: it is held for some instructions
/// only, and the system lends the holder the priority of who waits.
final class SoundRing {
  private let samples: UnsafeMutablePointer<Float>
  private let lock: UnsafeMutablePointer<os_unfair_lock>
  private let capacity: Int
  private var written = 0
  private var taken = 0

  init(capacity: Int) {
    self.capacity = capacity
    samples = .allocate(capacity: capacity)
    samples.initialize(repeating: 0, count: capacity)
    lock = .allocate(capacity: 1)
    lock.initialize(to: os_unfair_lock())
  }

  deinit {
    samples.deallocate()
    lock.deallocate()
  }

  private var bounds: (from: Int, to: Int) {
    os_unfair_lock_lock(lock)
    defer { os_unfair_lock_unlock(lock) }
    return (taken, written)
  }

  /// False, and nothing is written, when there is no room for all of it.
  func write(_ sound: UnsafePointer<Float>, _ count: Int) -> Bool {
    let (from, to) = bounds
    guard to - from + count <= capacity else { return false }
    let at = to % capacity
    let first = min(count, capacity - at)
    (samples + at).update(from: sound, count: first)
    samples.update(from: sound + first, count: count - first)
    os_unfair_lock_lock(lock)
    written = to + count
    os_unfair_lock_unlock(lock)
    return true
  }

  func read() -> [Float] {
    let (from, to) = bounds
    guard to > from else { return [] }
    let at = from % capacity
    let first = min(to - from, capacity - at)
    var sound = [Float](UnsafeBufferPointer(start: samples + at, count: first))
    sound += UnsafeBufferPointer(start: samples, count: to - from - first)
    os_unfair_lock_lock(lock)
    taken = to
    os_unfair_lock_unlock(lock)
    return sound
  }
}

/// No microphone: silence in the time of one, for a test in which the user is
/// not to be asked. It goes away as one would: with the device it stands for on
/// a Mac, with the session's on iOS.
final class SilentMicrophone: MicrophoneSource {
  private let device: String?
  private var timer: DispatchSourceTimer?
  private var sound: (([Float]) -> Void)?
  private var began = DispatchTime.now()
  private var given = 0
  #if os(macOS)
    private var watch: MicrophoneDeviceWatch?
  #else
    private var watch: MicrophoneSessionWatch?
  #endif

  init(device: String?) { self.device = device }

  func start(
    on queue: DispatchQueue, sound: @escaping ([Float]) -> Void, lost: @escaping () -> Void
  ) throws {
    self.sound = sound
    #if os(macOS)
      if let id = device.flatMap(MicrophoneDevices.find) {
        watch = MicrophoneDeviceWatch(id, on: queue, gone: lost, rate: {})
      }
    #else
      watch = MicrophoneSessionWatch(on: queue, gone: lost)
    #endif
    began = .now()
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now() + 0.01, repeating: 0.01)
    timer.setEventHandler { [weak self] in self?.give() }
    timer.resume()
    self.timer = timer
  }

  /// All that is due: late is not less.
  private func give() {
    let time = Double(DispatchTime.now().uptimeNanoseconds - began.uptimeNanoseconds) / 1e9
    let due = Int(time * Microphone.rate) - given
    guard due > 0 else { return }
    given += due
    sound?([Float](repeating: 0, count: due))
  }

  func stop() {
    timer?.cancel()
    timer = nil
    give()
    sound = nil
    watch = nil
  }
}
