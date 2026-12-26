import Foundation

/// How the app's audio session is to be set. The names are those of
/// `AppleSoundSetup` in Dart.
struct MpxSoundSetup: Equatable {
  var category: String
  var mode = "standard"
  var options: Set<String> = []
  /// The loudspeaker rather than the earpiece while no headset is connected.
  var prefersSpeaker = false
  var input = MpxSoundInput.system
}

/// The microphone a recording uses.
enum MpxSoundInput: Equatable {
  case system
  /// The headset's while one is connected, else the system's.
  case headset
  /// A port by its uid, the system's when it is not there.
  case port(String)
}

/// The session's own calls. The hand makes each of them on its queue.
protocol MpxSoundSession: AnyObject {
  /// Whether the category, mode and options are these now.
  func isSet(to setup: MpxSoundSetup) -> Bool
  func set(_ setup: MpxSoundSetup) throws
  func activate() throws
  func deactivate()
  func overrideToSpeaker(_ speaker: Bool) throws
  func prefer(_ input: MpxSoundInput) throws
  var hasHeadset: Bool { get }
  var otherAppPlays: Bool { get }
}

/// What the hand reports.
enum MpxSoundSignal: CustomStringConvertible {
  /// `paused` are the outputs an armed event paused already.
  case began(String, paused: [Int64])
  case ended(String)
  case headset(Bool)

  var description: String {
    switch self {
    case .began(let event, let paused): return "began \(event) \(paused)"
    case .ended(let event): return "ended \(event)"
    case .headset(let connected): return "headset \(connected)"
    }
  }
}

/// The arbiter's hand on the app's audio session: it sets what it is told and
/// tells what the system did. Without a session (macOS) every decision is
/// given.
///
/// Threads. Every call of the session is made on the hand's own queue. Events
/// are taken on whatever thread they come on, never on that queue, which may
/// be busy for a fifth of a second: what is armed pauses there and then, and
/// `send` is called there too.
public final class MpxSoundHand {
  private let session: MpxSoundSession?
  private let send: (MpxSoundSignal) -> Void
  private let queue = DispatchQueue(label: "dev.mpx.sound", qos: .userInitiated)

  // On the queue.
  private var wanted: (active: Bool, setup: MpxSoundSetup?)?
  /// Whether the session may be on by the hand's doing.
  private var isOn = false
  private var headset = false

  // Under the lock.
  private let lock = NSLock()
  private var lasting: Set<String> = []
  private var interruptions = 0
  private var armed: [String: [Int64]] = [:]
  private var isClosed = false

  private static let openLock = NSLock()
  private static weak var current: MpxSoundHand?

  /// Whether an arbiter owns the app's sound. While one does, nobody else
  /// sets the session.
  public static var isOpen: Bool { open != nil }

  fileprivate static var open: MpxSoundHand? {
    openLock.lock()
    defer { openLock.unlock() }
    return current
  }

  init(session: MpxSoundSession?, send: @escaping (MpxSoundSignal) -> Void) {
    self.session = session
    self.send = send
    Self.openLock.lock()
    Self.current = self
    Self.openLock.unlock()
    queue.async { self.readSurroundings() }
  }

  // MARK: Decisions

  /// Sets the session up and turns it on, or off for a rest. A nil `setup`
  /// leaves the category as it is. `done` is called on the queue.
  func apply(active: Bool, setup: MpxSoundSetup?, done: @escaping (Bool) -> Void) {
    queue.async { [self] in
      guard !closed else { return done(false) }
      wanted = (active, setup)
      let given = active ? hold(setup) : rest(setup)
      if active, !given { wanted = nil }
      readSurroundings()
      done(given)
    }
  }

  private func hold(_ setup: MpxSoundSetup?) -> Bool {
    lock.lock()
    let before = interruptions
    lock.unlock()
    if let session {
      isOn = true
      do {
        // Read back rather than remembered: a lost sound service forgets it
        // all.
        if let setup, !session.isSet(to: setup) { try session.set(setup) }
        try session.activate()
      } catch {
        return false
      }
      route()
    }
    // The sound is given, so an interruption from before is over, whether or
    // not its end is told.
    lock.lock()
    if interruptions == before { lasting.remove("interruption") }
    lock.unlock()
    return true
  }

  private func rest(_ setup: MpxSoundSetup?) -> Bool {
    guard let session, !MpxSoundGuests.areIn else { return true }
    if isOn {
      isOn = false
      MpxSoundOutputs.release()
      session.deactivate()
      try? session.overrideToSpeaker(false)
      try? session.prefer(.system)
    }
    guard let setup, !session.isSet(to: setup) else { return true }
    do { try session.set(setup) } catch { return false }
    return true
  }

  /// A device that cannot be had leaves the system's: the sound is given all
  /// the same.
  private func route() {
    guard let session, let wanted, wanted.active, let setup = wanted.setup else { return }
    try? session.overrideToSpeaker(setup.prefersSpeaker && !session.hasHeadset)
    try? session.prefer(setup.input)
  }

  /// What the system does not tell of while the app does not hold the sound.
  private func readSurroundings() {
    guard let session, !closed else { return }
    otherApp(plays: session.otherAppPlays)
    readHeadset()
  }

  private func readHeadset() {
    guard let session, !closed else { return }
    let connected = session.hasHeadset
    guard connected != headset else { return }
    headset = connected
    send(.headset(connected))
    route()
  }

  /// Turns the sound off and is silent from now on. Idempotent.
  func close() {
    lock.lock()
    let wasClosed = isClosed
    isClosed = true
    lock.unlock()
    Self.openLock.lock()
    if Self.current === self { Self.current = nil }
    Self.openLock.unlock()
    guard !wasClosed else { return }
    queue.async { [self] in
      wanted = nil
      if isOn, !MpxSoundGuests.areIn {
        MpxSoundOutputs.release()
        session?.deactivate()
      }
      isOn = false
    }
  }

  /// Waits for everything asked for so far.
  func settle() { queue.sync {} }

  // MARK: Events

  /// From now on the outputs named for an event pause as it begins.
  func arm(_ pauses: [String: [Int64]]) {
    lock.lock()
    armed = pauses
    lock.unlock()
  }

  func interrupted() { begin("interruption", lasts: true) }

  /// Without `resumes` the sound does not come back by itself.
  func interruptionEnded(resumes: Bool) {
    end("interruption") { if !resumes { self.begin("lostForGood", lasts: false) } }
  }

  func servicesReset() { begin("servicesReset", lasts: false) }

  func otherApp(plays: Bool) {
    if plays { begin("anotherApp", lasts: true) } else { end("anotherApp") }
  }

  /// The route changed, because its output went away when `outputGone`.
  func routeChanged(outputGone: Bool) {
    if outputGone { begin("outputGone", lasts: false) }
    queue.async { self.readHeadset() }
  }

  /// Reads again who else plays, after a time in the background.
  func returned() { queue.async { self.readSurroundings() } }

  private var closed: Bool {
    lock.lock()
    defer { lock.unlock() }
    return isClosed
  }

  private func begin(_ event: String, lasts: Bool) {
    lock.lock()
    guard !isClosed, !lasts || lasting.insert(event).inserted else { return lock.unlock() }
    if event == "interruption" { interruptions += 1 }
    let outputs = armed[event] ?? []
    lock.unlock()
    send(.began(event, paused: MpxSoundOutputs.pause(outputs)))
  }

  private func end(_ event: String, first: () -> Void = {}) {
    lock.lock()
    let went = !isClosed && lasting.remove(event) != nil
    lock.unlock()
    guard went else { return }
    first()
    send(.ended(event))
  }

  // MARK: Guests

  fileprivate func guest(enters calls: @escaping () -> Void) {
    queue.async { [self] in if wanted?.active != true { calls() } }
  }

  fileprivate func guestLeft(_ calls: @escaping () -> Void) {
    queue.async { [self] in
      guard let wanted else { return calls() }
      guard !wanted.active else { return }
      isOn = true
      _ = rest(wanted.setup)
    }
  }
}

/// Whoever still sets the app's audio session without a claim, and how it
/// keeps out of the arbiter's way. The player pool is the only one; this goes
/// once its players file claims.
public enum MpxSoundGuests {
  private static let lock = NSLock()
  private static var guests: Set<ObjectIdentifier> = []

  static var areIn: Bool {
    lock.lock()
    defer { lock.unlock() }
    return !guests.isEmpty
  }

  /// `guest` starts to sound; `calls` set the session for it. They run at
  /// once when no arbiter is there; else on its hand's queue, or never while a
  /// claim holds the sound.
  public static func enter(_ guest: AnyObject, _ calls: @escaping () -> Void) {
    lock.lock()
    guests.insert(ObjectIdentifier(guest))
    lock.unlock()
    if let hand = MpxSoundHand.open { hand.guest(enters: calls) } else { calls() }
  }

  /// `guest` is silent; `calls` turn the session off for it. They run when no
  /// arbiter is there; else its hand rests as it was told, unless a claim
  /// holds the sound.
  public static func leave(_ guest: AnyObject, _ calls: @escaping () -> Void) {
    lock.lock()
    guests.remove(ObjectIdentifier(guest))
    lock.unlock()
    if let hand = MpxSoundHand.open { hand.guestLeft(calls) } else { calls() }
  }
}
