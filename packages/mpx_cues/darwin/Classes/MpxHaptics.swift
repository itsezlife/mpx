#if os(iOS)
  import UIKit

  /// Haptics by the system's own generators. On the main thread, as all of the
  /// device's interface.
  final class MpxHaptics {
    private static let styles: [String: UIImpactFeedbackGenerator.FeedbackStyle] = [
      "light": .light, "medium": .medium, "heavy": .heavy, "soft": .soft, "rigid": .rigid,
    ]
    private static let results: [String: UINotificationFeedbackGenerator.FeedbackType] = [
      "success": .success, "warning": .warning, "error": .error,
    ]

    // Kept, as a generator let go of takes its haptic with it.
    private var impacts: [String: UIImpactFeedbackGenerator] = [:]
    private lazy var selection = UISelectionFeedbackGenerator()
    private lazy var notification = UINotificationFeedbackGenerator()

    func prepare(_ touch: String) {
      if let impact = impact(touch) {
        impact.prepare()
      } else if Self.results[touch] != nil {
        notification.prepare()
      } else {
        selection.prepare()
      }
    }

    func play(_ touch: String, intensity: Double, after: Int) {
      guard after <= 0 else {
        return DispatchQueue.main.asyncAfter(deadline: .now() + .microseconds(after)) {
          [weak self] in self?.play(touch, intensity: intensity, after: 0)
        }
      }
      if let impact = impact(touch) {
        impact.impactOccurred(intensity: intensity)
      } else if let result = Self.results[touch] {
        notification.notificationOccurred(result)
      } else {
        selection.selectionChanged()
      }
    }

    private func impact(_ touch: String) -> UIImpactFeedbackGenerator? {
      guard let style = Self.styles[touch] else { return nil }
      if let made = impacts[touch] { return made }
      let made = UIImpactFeedbackGenerator(style: style)
      impacts[touch] = made
      return made
    }
  }
#endif
