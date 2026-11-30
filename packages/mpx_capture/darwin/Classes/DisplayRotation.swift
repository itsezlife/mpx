import Foundation

#if os(iOS)
  import UIKit
#endif

/// The interface's rotation as quarter turns clockwise of a portrait frame
/// (0 portrait, 1 landscape with the home side on the left, 2 upside down,
/// 3 landscape with the home side on the right), followed while started:
/// `onChange` runs on the main thread with each new value. Always 0 on
/// macOS.
///
/// The interface's orientation, not the device's: the preview stands
/// upright in the interface the user sees, and a photo or a video is saved
/// as that preview shows it. A device turned flat, or past what the app
/// allows, changes nothing.
final class DisplayRotation {
  private let onChange: (Int) -> Void
  private var last = 0
  private var started = false
  private var observers: [NSObjectProtocol] = []
  private var geometry: NSKeyValueObservation?

  init(_ onChange: @escaping (Int) -> Void) {
    self.onChange = onChange
  }

  /// The quarter turns now. On the main thread.
  var turns: Int {
    #if os(iOS)
      return Self.turns(of: Self.scene?.interfaceOrientation ?? .portrait)
    #else
      return 0
    #endif
  }

  /// Starts following. On the main thread.
  func start() {
    #if os(iOS)
      guard !started else { return }
      started = true
      last = turns
      if #available(iOS 16.0, *), let scene = Self.scene {
        // The scene's geometry changes once the interface has turned.
        geometry = scene.observe(\.effectiveGeometry, options: [.new]) { [weak self] _, _ in
          DispatchQueue.main.async { self?.check() }
        }
      } else {
        // The device turns first and the interface follows within its
        // animation: read it now and once more when the turn has settled.
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        observers.append(
          NotificationCenter.default.addObserver(
            forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main
          ) { [weak self] _ in
            self?.check()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.check() }
          })
      }
    #endif
  }

  /// Stops following. On the main thread.
  func stop() {
    #if os(iOS)
      guard started else { return }
      started = false
      geometry?.invalidate()
      geometry = nil
      if !observers.isEmpty {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
      }
    #endif
  }

  private func check() {
    guard started else { return }
    let now = turns
    guard now != last else { return }
    last = now
    onChange(now)
  }

  #if os(iOS)
    private static var scene: UIWindowScene? {
      let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }

    /// The quarter turns clockwise that stand a portrait frame upright in an
    /// interface at `orientation`.
    static func turns(of orientation: UIInterfaceOrientation) -> Int {
      switch orientation {
      case .landscapeLeft: return 1
      case .portraitUpsideDown: return 2
      case .landscapeRight: return 3
      default: return 0
      }
    }
  #endif
}
