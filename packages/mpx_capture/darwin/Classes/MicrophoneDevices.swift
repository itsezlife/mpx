import AVFoundation

#if os(macOS)
  import CoreAudio
#endif

/// The microphones there are. Asks the user nothing and sets nothing.
enum MicrophoneDevices {
  /// Not on the main thread: the system may take its time.
  static func all() -> [[String: Any]] {
    #if os(iOS)
      // The session is only read: which microphone it uses is the sound
      // arbiter's to say.
      let session = AVAudioSession.sharedInstance()
      let ports = session.availableInputs ?? []
      if !ports.isEmpty {
        let current = session.currentRoute.inputs.first?.uid ?? ports[0].uid
        return ports.map { ["id": $0.uid, "name": $0.portName, "isDefault": $0.uid == current] }
      }
      // A session that does not record has no inputs to name.
      let devices = [AVCaptureDevice.default(for: .audio)].compactMap { $0 }
    #else
      let types: [AVCaptureDevice.DeviceType]
      if #available(macOS 14, *) {
        types = [.microphone, .external]
      } else {
        types = [.builtInMicrophone, .externalUnknown]
      }
      let devices = AVCaptureDevice.DiscoverySession(
        deviceTypes: types, mediaType: .audio, position: .unspecified
      ).devices
    #endif
    let standard = AVCaptureDevice.default(for: .audio)?.uniqueID
    return devices.map {
      ["id": $0.uniqueID, "name": $0.localizedName, "isDefault": $0.uniqueID == standard]
    }
  }

  #if os(macOS)
    /// The device with this uid, or nil when it is not there.
    static func find(_ uid: String) -> AudioDeviceID? {
      var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
      var name = uid as CFString
      var device = AudioDeviceID(kAudioObjectUnknown)
      var size = UInt32(MemoryLayout<AudioDeviceID>.size)
      let status = withUnsafePointer(to: &name) {
        AudioObjectGetPropertyData(
          AudioObjectID(kAudioObjectSystemObject), &address,
          UInt32(MemoryLayout<CFString>.size), $0, &size, &device)
      }
      return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    static func standard() -> AudioDeviceID? {
      let device = number(
        AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice)
      return device == kAudioObjectUnknown ? nil : device
    }

    /// 0 when it cannot be read, as of a device that is gone.
    fileprivate static func number(
      _ object: AudioObjectID, _ property: AudioObjectPropertySelector
    ) -> UInt32 {
      var address = AudioObjectPropertyAddress(
        mSelector: property, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
      var value: UInt32 = 0
      var size = UInt32(MemoryLayout<UInt32>.size)
      let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
      return status == noErr ? value : 0
    }
  #endif
}

#if os(macOS)
  /// Hears of one device until it is let go of.
  final class MicrophoneDeviceWatch {
    private let device: AudioDeviceID
    private let queue: DispatchQueue
    private var listeners: [(AudioObjectPropertySelector, AudioObjectPropertyListenerBlock)] = []

    /// On `queue`: `gone` when the device went away, `rate` when it changed
    /// its samples a second.
    init(
      _ device: AudioDeviceID, on queue: DispatchQueue, gone: @escaping () -> Void,
      rate: @escaping () -> Void
    ) {
      self.device = device
      self.queue = queue
      listeners = [
        (
          kAudioDevicePropertyDeviceIsAlive,
          { _, _ in
            if MicrophoneDevices.number(device, kAudioDevicePropertyDeviceIsAlive) == 0 { gone() }
          }
        ),
        (kAudioDevicePropertyNominalSampleRate, { _, _ in rate() }),
      ]
      each { AudioObjectAddPropertyListenerBlock(device, &$0, queue, $1) }
    }

    deinit { each { AudioObjectRemovePropertyListenerBlock(device, &$0, queue, $1) } }

    private func each(
      _ work: (inout AudioObjectPropertyAddress, @escaping AudioObjectPropertyListenerBlock) -> Void
    ) {
      for (property, listener) in listeners {
        var address = AudioObjectPropertyAddress(
          mSelector: property, mScope: kAudioObjectPropertyScopeGlobal,
          mElement: kAudioObjectPropertyElementMain)
        work(&address, listener)
      }
    }
  }
#endif

#if os(iOS)
  /// Hears when the microphone the session records with goes away. The session
  /// is only read.
  final class MicrophoneSessionWatch {
    private let queue: DispatchQueue
    private let gone: () -> Void
    private var observers: [NSObjectProtocol] = []
    /// The microphone in use. On the queue.
    private var port: String?

    /// Created on `queue`; `gone` is called there.
    init(on queue: DispatchQueue, gone: @escaping () -> Void) {
      (self.queue, self.gone) = (queue, gone)
      port = AVAudioSession.sharedInstance().currentRoute.inputs.first?.uid
      observe(AVAudioSession.mediaServicesWereResetNotification) { watch, _ in watch.gone() }
      observe(AVAudioSession.routeChangeNotification) { watch, note in
        let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
        watch.routeChanged(
          deviceGone: reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue)
      }
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    private func observe(
      _ name: Notification.Name, _ heard: @escaping (MicrophoneSessionWatch, Notification) -> Void
    ) {
      observers.append(
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) {
          [weak self, queue] note in queue.async { if let self { heard(self, note) } }
        })
    }

    /// The system goes on with another microphone when ours goes away.
    private func routeChanged(deviceGone: Bool) {
      let session = AVAudioSession.sharedInstance()
      let inputs = session.availableInputs ?? []
      if deviceGone, let port, !inputs.contains(where: { $0.uid == port }) {
        gone()
      } else {
        port = session.currentRoute.inputs.first?.uid ?? port
      }
    }
  }
#endif
