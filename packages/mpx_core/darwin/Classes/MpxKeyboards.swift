#if os(iOS)
  import UIKit

  /// The keyboards turned on in the settings, by their languages. Emoji and
  /// dictation stand among them with a word in place of a tag.
  enum MpxKeyboards {
    static var all: [String] { UITextInputMode.activeInputModes.compactMap(\.primaryLanguage) }

    /// Only the field that is typed into knows it; nil without one.
    static var current: String? {
      let search = MpxFieldSearch()
      UIApplication.shared.sendAction(
        #selector(UIResponder.mpxFound(by:)), to: nil, from: search, for: nil)
      return search.found?.textInputMode?.primaryLanguage
    }

    /// The second covers a field that opens with the keyboard it had before.
    static var changes: [(NotificationCenter, Notification.Name)] {
      [
        (.default, UITextInputMode.currentInputModeDidChangeNotification),
        (.default, UIResponder.keyboardDidShowNotification),
      ]
    }
  }

  /// An action without a target goes to the first responder, which is how it is
  /// found without a walk through the views.
  private final class MpxFieldSearch: NSObject {
    weak var found: UIResponder?
  }

  extension UIResponder {
    @objc fileprivate func mpxFound(by search: Any) {
      (search as? MpxFieldSearch)?.found = self
    }
  }
#elseif os(macOS)
  import Carbon
  import Foundation

  /// The input sources turned on in the settings, by their languages. A layout
  /// names every language it can type; the first is the one it is for.
  enum MpxKeyboards {
    static var all: [String] {
      let filter =
        [
          kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as Any,
          kTISPropertyInputSourceIsSelectCapable as String: true,
        ] as CFDictionary
      let sources =
        TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] ?? []
      return sources.compactMap(language)
    }

    static var current: String? {
      (TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()).flatMap(language)
    }

    static var changes: [(NotificationCenter, Notification.Name)] {
      [kTISNotifySelectedKeyboardInputSourceChanged, kTISNotifyEnabledKeyboardInputSourcesChanged]
        .compactMap { $0 as String? }
        .map { (DistributedNotificationCenter.default(), Notification.Name($0)) }
    }

    private static func language(of source: TISInputSource) -> String? {
      guard let languages = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages)
      else { return nil }
      return (Unmanaged<CFArray>.fromOpaque(languages).takeUnretainedValue() as? [String])?.first
    }
  }
#endif
