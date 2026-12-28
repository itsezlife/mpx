import Foundation

/// One player of one sample: it plays the file once from its start.
protocol MpxSamplePlayer: AnyObject {
  var volume: Float { get set }
  /// Told on any thread when the sound came to its end by itself.
  var onEnd: (() -> Void)? { get set }
  func prepare()
  /// Whether it started.
  func play() -> Bool
  func fadeOut(_ seconds: TimeInterval)
  /// Silences it and goes back to the start.
  func stop()
}

/// The open samples and what sounds of them.
///
/// Every player is touched on one queue alone, so a call returns at once. Each
/// voice has a player of its own; one waits ahead for each sample, and a
/// player whose voice is over is used again.
final class MpxSamples {
  private final class Sample {
    let file: Data
    var waiting: [MpxSamplePlayer] = []

    init(_ file: Data) { self.file = file }
  }

  private final class Voice {
    let player: MpxSamplePlayer
    /// Nil once closed, and then the player is not kept.
    weak var sample: Sample?
    let ended: (Bool) -> Void

    init(_ player: MpxSamplePlayer, of sample: Sample, ended: @escaping (Bool) -> Void) {
      self.player = player
      self.sample = sample
      self.ended = ended
    }
  }

  /// Long enough for no click, too short to be heard as a fade.
  private static let stopFade = 0.01
  /// How many players of a sample are kept for later.
  private static let kept = 4

  private let make: (Data) -> MpxSamplePlayer?
  private let mayPrepare: () -> Bool
  private let queue = DispatchQueue(label: "dev.mpx.cues", qos: .userInteractive)

  // On the queue.
  private var samples: [Int: Sample] = [:]
  private var voices: [Int: Voice] = [:]
  private var last = 0
  private var isDetached = false

  /// `make` gives a player of a file, or nil when it cannot be read.
  /// `mayPrepare` says whether a player may be made ready now: that turns the
  /// app's audio session on.
  init(make: @escaping (Data) -> MpxSamplePlayer?, mayPrepare: @escaping () -> Bool) {
    self.make = make
    self.mayPrepare = mayPrepare
  }

  /// Opens a file and gives its number, nil when it cannot be read. The
  /// answers are given on the queue.
  func open(_ file: Data, _ opened: @escaping (Int?) -> Void) {
    queue.async { [self] in
      let sample = Sample(file)
      guard !isDetached, wait(for: sample) else { return opened(nil) }
      last += 1
      samples[last] = sample
      opened(last)
    }
  }

  /// Forgets a sample. What sounds of it goes on.
  func close(_ sample: Int) {
    queue.async { self.samples[sample] = nil }
  }

  /// Plays an open sample as `voice`. `ended` is called once: when it is over,
  /// or at once with false when it did not start.
  func play(
    _ sample: Int, voice id: Int, volume: Float, _ ended: @escaping (Bool) -> Void
  ) {
    queue.async { [self] in
      guard let sample = samples[sample], let player = sample.waiting.popLast() ?? make(sample.file)
      else { return ended(false) }
      let voice = Voice(player, of: sample, ended: ended)
      player.volume = volume
      player.onEnd = { [weak self, weak voice] in
        self?.queue.async {
          guard let self, let voice, self.voices[id] === voice else { return }
          self.end(id)
        }
      }
      guard player.play() else {
        player.onEnd = nil
        return ended(false)
      }
      voices[id] = voice
      if sample.waiting.isEmpty { _ = wait(for: sample) }
    }
  }

  /// Ends a voice without a click.
  func stop(_ id: Int) {
    queue.async { [self] in
      guard let voice = voices[id] else { return }
      voice.player.fadeOut(Self.stopFade)
      queue.asyncAfter(deadline: .now() + Self.stopFade) {
        if self.voices[id] === voice { self.end(id) }
      }
    }
  }

  /// The system took the sound: it paused every player, and none would end.
  func interrupted() {
    queue.async { self.endAll() }
  }

  /// The system's sound service is gone, and every player with it.
  func servicesLost() {
    queue.async { [self] in
      endAll()
      for sample in samples.values { sample.waiting = [] }
    }
  }

  /// Ends every voice and returns when all stand. Not to be called on the
  /// queue.
  func release() { queue.sync { endAll() } }

  /// The engine is gone.
  func detach() {
    queue.async { [self] in
      isDetached = true
      endAll()
      samples = [:]
    }
  }

  /// Waits for everything asked for so far.
  func settle() { queue.sync {} }

  /// Makes a player that waits for the next play. False when there is none.
  private func wait(for sample: Sample) -> Bool {
    guard let player = make(sample.file) else { return false }
    keep(player, for: sample)
    return true
  }

  private func keep(_ player: MpxSamplePlayer, for sample: Sample) {
    guard sample.waiting.count < Self.kept else { return }
    if mayPrepare() { player.prepare() }
    sample.waiting.append(player)
  }

  private func end(_ id: Int) {
    guard let voice = voices.removeValue(forKey: id) else { return }
    voice.player.onEnd = nil
    voice.player.stop()
    if let sample = voice.sample { keep(voice.player, for: sample) }
    voice.ended(true)
  }

  private func endAll() {
    for id in Array(voices.keys) { end(id) }
  }
}
