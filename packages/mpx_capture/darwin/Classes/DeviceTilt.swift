import Foundation

#if os(iOS)
  import CoreMotion
#endif

/// Which way is up in the device's own axes (x to its right side, y to its
/// top edge, z out of the screen), from its motion sensors while started.
/// Never known on macOS, nor on a device without the sensors.
///
/// `DisplayRotation` tells the quarter a photo is saved in; this the few
/// degrees past it, which the Dart side turns into the photo's level angle.
final class DeviceTilt {
  #if os(iOS)
    private let motion = CMMotionManager()
  #endif

  /// The way up now, or nil when not known.
  var up: [Double]? {
    #if os(iOS)
      guard motion.isDeviceMotionActive, let gravity = motion.deviceMotion?.gravity else {
        return nil
      }
      return [-gravity.x, -gravity.y, -gravity.z]
    #else
      return nil
    #endif
  }

  func start() {
    #if os(iOS)
      guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
      motion.deviceMotionUpdateInterval = 0.1
      motion.startDeviceMotionUpdates()
    #endif
  }

  func stop() {
    #if os(iOS)
      motion.stopDeviceMotionUpdates()
    #endif
  }
}
