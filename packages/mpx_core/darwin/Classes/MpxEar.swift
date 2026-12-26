import Foundation

/// What is to be read of the phone at the ear. Every part is off by default.
struct MpxEarSense: Equatable {
  var near = false
  /// Seconds between two readings of the motion; nil for none.
  var motionEvery: TimeInterval?
}

/// The platform's own calls. What it reads it hands to `MpxEar`.
protocol MpxEarSystem: AnyObject {
  /// Whether the device has them; asked once.
  var hasDistance: Bool { get }
  var hasMotion: Bool { get }
  /// Whether something is at the earpiece, while that is read.
  var isNear: Bool { get }
  func readDistance(_ reads: Bool)
  func readMotion(every: TimeInterval?)
}

/// Brings the sensors from one wish to the next, and puts what they read into
/// the units and the frame Dart knows.
final class MpxEar {
  typealias Read = (_ kind: String, _ at: Int64, _ values: [Double]) -> Void

  /// Metres per second squared in one unit of gravity. Turned round: the
  /// system tells where gravity pulls, and the seam what holds against it.
  private static let gravity = -9.80665

  private let system: MpxEarSystem
  private let read: Read
  private var sensed = MpxEarSense()
  private var isClosed = false

  init(system: MpxEarSystem, read: @escaping Read) {
    self.system = system
    self.read = read
  }

  func sense(_ wanted: MpxEarSense) {
    guard !isClosed else { return }
    let before = sensed
    sensed = wanted
    if wanted.near != before.near {
      system.readDistance(wanted.near)
      // The system tells changes only.
      if wanted.near { nearChanged(at: ProcessInfo.processInfo.systemUptime) }
    }
    if wanted.motionEvery != before.motionEvery {
      system.readMotion(every: wanted.motionEvery)
    }
  }

  /// Gives all of it back. Idempotent.
  func close() {
    sense(MpxEarSense())
    isClosed = true
  }

  /// The system says whether something is near, which is all it knows of the
  /// distance: none of it, or all of it.
  func nearChanged(at: TimeInterval) {
    guard sensed.near else { return }
    read("distance", Self.micros(at), [system.isNear ? 0 : 1, 1])
  }

  /// One reading of the motion, in units of gravity: `gravity` points down.
  func moved(
    at: TimeInterval, gravity: (Double, Double, Double), movement: (Double, Double, Double)
  ) {
    guard sensed.motionEvery != nil else { return }
    read("gravity", Self.micros(at), Self.metres(gravity))
    read("movement", Self.micros(at), Self.metres(movement))
  }

  private static func micros(_ seconds: TimeInterval) -> Int64 {
    Int64((seconds * 1_000_000).rounded())
  }

  private static func metres(_ value: (Double, Double, Double)) -> [Double] {
    [value.0 * gravity, value.1 * gravity, value.2 * gravity]
  }
}
