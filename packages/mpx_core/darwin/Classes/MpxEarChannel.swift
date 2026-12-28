#if os(iOS)
  import CoreMotion
  import UIKit

  /// The sensors as `PlatformEarSensors` in Dart speaks to them, without the
  /// engine's types. The one opened last reads. Everything is on the main
  /// thread.
  @objc public final class MpxEarChannel: NSObject {
    public typealias Tell = (_ caller: Int, _ kind: String, _ at: Int64, _ values: [NSNumber]) ->
      Void

    private let tell: Tell
    private var id = 0
    private var ear: MpxEar?
    private var device: MpxEarDevice?

    @objc public init(tell: @escaping Tell) {
      self.tell = tell
    }

    /// Does what `method` says and answers once. False for a method it does
    /// not have, which it leaves unanswered.
    @objc public func handle(
      _ method: String, arguments: [String: Any], answer: @escaping (Any?) -> Void
    ) -> Bool {
      let caller = arguments["ear"] as? Int ?? 0
      switch method {
      case "open": answer(open(caller))
      case "sense":
        if caller == id {
          // The system darkens the screen itself while it reads the distance.
          ear?.sense(
            MpxEarSense(
              near: arguments["near"] as? Bool ?? false,
              motionEvery: (arguments["motionEvery"] as? Int).map { Double($0) / 1_000_000 }))
        }
        answer(nil)
      case "close":
        if caller == id { close() }
        answer(nil)
      default: return false
      }
      return true
    }

    /// The engine goes away.
    @objc public func detach() { close() }

    private func open(_ caller: Int) -> [String: Bool] {
      close()
      id = caller
      let device = MpxEarDevice()
      let ear = MpxEar(system: device) { [weak self] kind, at, values in
        guard let self, self.id == caller else { return }
        self.tell(caller, kind, at, values.map { NSNumber(value: $0) })
      }
      device.ear = ear
      self.device = device
      self.ear = ear
      return ["near": device.hasDistance, "motion": device.hasMotion]
    }

    private func close() {
      ear?.close()
      ear = nil
      device = nil
      id = 0
    }
  }

  /// The device's own sensors. It asks for no permission.
  final class MpxEarDevice: MpxEarSystem {
    weak var ear: MpxEar?
    private let motion = CMMotionManager()
    private var observer: NSObjectProtocol?

    /// The system tells it only by turning the sensor on.
    let hasDistance: Bool = {
      let device = UIDevice.current
      if device.isProximityMonitoringEnabled { return true }
      device.isProximityMonitoringEnabled = true
      defer { device.isProximityMonitoringEnabled = false }
      return device.isProximityMonitoringEnabled
    }()

    var hasMotion: Bool { motion.isDeviceMotionAvailable }
    var isNear: Bool { UIDevice.current.proximityState }

    func readDistance(_ reads: Bool) {
      if let observer { NotificationCenter.default.removeObserver(observer) }
      observer = nil
      UIDevice.current.isProximityMonitoringEnabled = reads
      guard reads else { return }
      observer = NotificationCenter.default.addObserver(
        forName: UIDevice.proximityStateDidChangeNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.ear?.nearChanged(at: ProcessInfo.processInfo.systemUptime) }
    }

    func readMotion(every: TimeInterval?) {
      motion.stopDeviceMotionUpdates()
      guard let every else { return }
      motion.deviceMotionUpdateInterval = every
      motion.startDeviceMotionUpdates(to: .main) { [weak self] sample, _ in
        guard let sample else { return }
        let (gravity, movement) = (sample.gravity, sample.userAcceleration)
        self?.ear?.moved(
          at: sample.timestamp, gravity: (gravity.x, gravity.y, gravity.z),
          movement: (movement.x, movement.y, movement.z))
      }
    }
  }
#endif
