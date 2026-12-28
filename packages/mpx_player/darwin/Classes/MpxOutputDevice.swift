#if os(macOS)
  import CoreAudio
  import Foundation

  /// The output device a player was sent to, for as long as it is there.
  ///
  /// A player that plays into a device that is gone fails some seconds later, so it
  /// is given the system's own choice instead. Every method runs on the main
  /// thread.
  final class MpxOutputDevice {
    private let use: (String?) -> Void
    private var chosen: String?
    private var used: String?
    private var watch: AudioObjectPropertyListenerBlock?

    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static var devices = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDevices,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)

    /// `use` is told the device to play in, nil for the system's own choice.
    init(use: @escaping (String?) -> Void) {
      self.use = use
    }

    deinit { stopWatching() }

    func choose(_ id: String?) {
      chosen = id
      if id == nil {
        stopWatching()
      } else if watch == nil {
        let watch: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.settle() }
        self.watch = watch
        AudioObjectAddPropertyListenerBlock(Self.system, &Self.devices, .main, watch)
      }
      settle()
    }

    private func settle() {
      let next = chosen.flatMap(Self.uid)
      if next == used { return }
      used = next
      use(next)
    }

    private func stopWatching() {
      guard let watch else { return }
      self.watch = nil
      AudioObjectRemovePropertyListenerBlock(Self.system, &Self.devices, .main, watch)
    }

    /// The system's id of the device named `id` while it is there. The device layer
    /// of the core names a device by the bytes of that id in hex.
    private static func uid(of id: String) -> String? {
      if isThere(id) { return id }
      guard let named = text(ofHex: id), isThere(named) else { return nil }
      return named
    }

    private static func text(ofHex hex: String) -> String? {
      let digits = hex.compactMap(\.hexDigitValue)
      guard digits.count == hex.count, digits.count % 2 == 0 else { return nil }
      let bytes = stride(from: 0, to: digits.count, by: 2).map {
        UInt8(digits[$0] << 4 | digits[$0 + 1])
      }
      return String(bytes: bytes, encoding: .utf8)
    }

    private static func isThere(_ id: String) -> Bool {
      var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
      var uid = id as CFString
      var device = AudioObjectID(kAudioObjectUnknown)
      var size = UInt32(MemoryLayout<AudioObjectID>.size)
      let status = withUnsafeMutablePointer(to: &uid) {
        AudioObjectGetPropertyData(
          system, &address, UInt32(MemoryLayout<CFString>.size), $0, &size, &device)
      }
      return status == noErr && device != kAudioObjectUnknown
    }
  }
#endif
