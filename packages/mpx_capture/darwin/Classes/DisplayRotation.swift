import Foundation

#if os(iOS)
  import UIKit
#endif

/// The interface's rotation as quarter turns clockwise of a portrait frame
/// (0 portrait, 1 landscape with the home side on the left, 2 upside down,
/// 3 landscape with the home side on the right) and the shape of the
/// scene the interface is laid out in, followed while started: `onChange`
/// runs on the main thread when either changes, in the same pass as the
/// geometry change (no hop), so the turn leaves before the frame of the new
/// size. Always 0, and no shape, on macOS.
///
/// The interface's orientation, not the device's: the preview stands
/// upright in the interface the user sees, and a photo or a video is saved
/// as that preview shows it. A device turned flat, or past what the app
/// allows, changes nothing.
final class DisplayRotation {
  private let onChange: (Int, Bool?) -> Void
  private var last = 0
  private var lastLandscape: Bool?
  private var started = false
  private var observers: [NSObjectProtocol] = []
  private var geometry: NSKeyValueObservation?

  init(_ onChange: @escaping (Int, Bool?) -> Void) {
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

  /// Whether the scene is wider than tall now, or nil without one. On the
  /// main thread.
  var landscape: Bool? {
    #if os(iOS)
      guard let bounds = Self.scene?.coordinateSpace.bounds, bounds.width > 0, bounds.height > 0
      else { return nil }
      return bounds.width > bounds.height
    #else
      return nil
    #endif
  }

  /// Starts following. On the main thread.
  func start() {
    #if os(iOS)
      guard !started else { return }
      started = true
      last = turns
      lastLandscape = landscape
      if #available(iOS 16.0, *), let scene = Self.scene {
        // The scene's geometry changes once the interface has turned: read
        // at once on the main thread, where it changes, so the turn leaves
        // before the interface draws its new size.
        geometry = scene.observe(\.effectiveGeometry, options: [.new]) { [weak self] _, _ in
          if Thread.isMainThread {
            self?.check()
          } else {
            DispatchQueue.main.async { self?.check() }
          }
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
    let nowLandscape = landscape
    guard now != last || nowLandscape != lastLandscape else { return }
    last = now
    lastLandscape = nowLandscape
    onChange(now, nowLandscape)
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
