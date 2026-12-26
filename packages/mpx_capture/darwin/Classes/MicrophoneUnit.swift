import AVFoundation
import AudioToolbox

/// The system's microphone through an input unit of our own.
///
/// It sets nothing of the app's audio session on iOS: there the microphone is
/// the session's, and without a session that records none opens. On a Mac the
/// unit opens the device by its uid, or the default one.
final class MicrophoneUnit: MicrophoneSource {
  private let device: String?
  private var queue: DispatchQueue!
  private var sound: (([Float]) -> Void)?
  private var lost: (() -> Void)?

  private var tap: MicrophoneTap?
  private var signal: DispatchSourceUserDataAdd?
  /// Nil where the unit gives the rate we want by itself.
  private var rate: MicrophoneRate?
  #if os(iOS)
    private var watch: MicrophoneSessionWatch?
  #else
    private var watch: MicrophoneDeviceWatch?
  #endif

  init(device: String?) { self.device = device }

  func start(
    on queue: DispatchQueue, sound: @escaping ([Float]) -> Void, lost: @escaping () -> Void
  ) throws {
    (self.queue, self.sound, self.lost) = (queue, sound, lost)
    do {
      try begin()
    } catch {
      stop()
      throw error
    }
  }

  func stop() {
    watch = nil
    end()
    (sound, lost) = (nil, nil)
  }

  private func begin() throws {
    #if os(iOS)
      watch = MicrophoneSessionWatch(on: queue) { [weak self] in self?.lost?() }
      // The unit brings any rate of the hardware to ours, also when the route
      // and with it the rate change.
      let hardwareRate = Microphone.rate
      let tap = try MicrophoneTap(rate: hardwareRate)
    #else
      guard let id = device.flatMap(MicrophoneDevices.find) ?? MicrophoneDevices.standard() else {
        throw CaptureError.failed("there is no microphone")
      }
      if watch == nil {
        watch = MicrophoneDeviceWatch(
          id, on: queue, gone: { [weak self] in self?.lost?() },
          rate: { [weak self] in self?.restart(on: id) })
      }
      let tap = try MicrophoneTap(device: id)
      let hardwareRate = tap.rate
    #endif
    self.tap = tap
    rate = hardwareRate == Microphone.rate ? nil : try MicrophoneRate(from: hardwareRate)
    let signal = DispatchSource.makeUserDataAddSource(queue: queue)
    signal.setEventHandler { [weak self] in self?.drain() }
    signal.resume()
    self.signal = signal
    try tap.start(heard: { signal.add(data: 1) }, stopped: { [weak self] in self?.lookLater() })
  }

  private func end() {
    signal?.cancel()
    signal = nil
    tap?.stop()
    drain()
    tap = nil
    if let rest = rate?.finish(), !rest.isEmpty { sound?(rest) }
    rate = nil
  }

  private func drain() {
    guard let heard = tap?.ring.read(), !heard.isEmpty else { return }
    sound?(rate?.add(heard) ?? heard)
  }

  /// A unit that stands still is not always a lost device: a call stops it too,
  /// and that is the sound arbiter's to tell. By the time we look again it has,
  /// and whoever records has closed us.
  private func lookLater() {
    queue?.asyncAfter(deadline: .now() + 0.5) { [weak self] in
      guard let self, let tap = self.tap, !tap.isRunning else { return }
      self.lost?()
    }
  }

  #if os(macOS)
    /// The unit does not follow its device to another rate.
    private func restart(on id: AudioDeviceID) {
      guard let tap, tap.rate != MicrophoneTap.rate(of: id) else { return }
      end()
      do { try begin() } catch { lost?() }
    }
  #endif
}

/// The unit itself, and what its thread writes to.
final class MicrophoneTap {
  /// More than two seconds: a queue that is later than that loses sound.
  let ring = SoundRing(capacity: 1 << 17)
  let rate: Double

  private static let mostFrames = 4096
  private let unit: AudioUnit
  private let samples = UnsafeMutablePointer<Float>.allocate(capacity: mostFrames)
  private var heard: () -> Void = {}
  private var stopped: () -> Void = {}
  private var isFree = false

  #if os(iOS)
    init(rate: Double) throws {
      self.rate = rate
      unit = try Self.make(kAudioUnitSubType_RemoteIO)
      try setUp()
    }
  #else
    init(device: AudioDeviceID) throws {
      rate = Self.rate(of: device)
      unit = try Self.make(kAudioUnitSubType_HALOutput)
      try setUp(device: device)
    }

    static func rate(of device: AudioDeviceID) -> Double {
      var address = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyNominalSampleRate,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
      var rate = 0.0
      var size = UInt32(MemoryLayout<Double>.size)
      AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate)
      return rate
    }
  #endif

  deinit {
    stop()
    samples.deallocate()
  }

  private static func make(_ kind: OSType) throws -> AudioUnit {
    var what = AudioComponentDescription(
      componentType: kAudioUnitType_Output, componentSubType: kind,
      componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0,
      componentFlagsMask: 0)
    var unit: AudioUnit?
    guard let component = AudioComponentFindNext(nil, &what),
      AudioComponentInstanceNew(component, &unit) == noErr, let unit
    else { throw CaptureError.failed("no input unit") }
    return unit
  }

  /// Element 1 of an output unit is the microphone, 0 the loudspeaker.
  private func setUp(device: UInt32? = nil) throws {
    try set(kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, UInt32(1))
    try set(kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, UInt32(0))
    #if os(macOS)
      if let device {
        try set(kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, device)
      }
    #endif
    // Of a device with more channels it is the first.
    try set(
      kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1,
      AudioStreamBasicDescription(
        mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kAudioFormatFlagsNativeFloatPacked, mBytesPerPacket: 4,
        mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32,
        mReserved: 0))
    try set(
      kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0,
      UInt32(Self.mostFrames))
    let me = Unmanaged.passUnretained(self).toOpaque()
    try set(
      kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0,
      AURenderCallbackStruct(
        inputProc: { me, flags, time, element, frames, _ in
          Unmanaged<MicrophoneTap>.fromOpaque(me).takeUnretainedValue()
            .take(flags, time, element, frames)
        }, inputProcRefCon: me))
    try check(AudioUnitInitialize(unit), "set up")
    AudioUnitAddPropertyListener(
      unit, kAudioOutputUnitProperty_IsRunning,
      { me, _, _, _, _ in
        let tap = Unmanaged<MicrophoneTap>.fromOpaque(me).takeUnretainedValue()
        if !tap.isRunning { tap.stopped() }
      }, me)
  }

  private func set<T>(
    _ property: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement,
    _ value: T
  ) throws {
    var value = value
    try check(
      AudioUnitSetProperty(
        unit, property, scope, element, &value, UInt32(MemoryLayout<T>.size)),
      "set property \(property) of")
  }

  private func check(_ status: OSStatus, _ what: String) throws {
    if status != noErr {
      throw CaptureError.failed("cannot \(what) the microphone: \(status)")
    }
  }

  var isRunning: Bool {
    var runs: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    AudioUnitGetProperty(
      unit, kAudioOutputUnitProperty_IsRunning, kAudioUnitScope_Global, 0, &runs, &size)
    return runs != 0
  }

  /// `heard` is called on the device's thread, `stopped` on any, when the unit
  /// stands still.
  func start(heard: @escaping () -> Void, stopped: @escaping () -> Void) throws {
    (self.heard, self.stopped) = (heard, stopped)
    try check(AudioOutputUnitStart(unit), "start")
  }

  /// No thread writes any more once it returned.
  func stop() {
    guard !isFree else { return }
    isFree = true
    AudioOutputUnitStop(unit)
    AudioUnitUninitialize(unit)
    AudioComponentInstanceDispose(unit)
  }

  /// On the device's thread: it neither waits nor allocates.
  private func take(
    _ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
    _ time: UnsafePointer<AudioTimeStamp>, _ element: UInt32, _ frames: UInt32
  ) -> OSStatus {
    guard frames <= Self.mostFrames else { return kAudioUnitErr_TooManyFramesToProcess }
    var list = AudioBufferList(
      mNumberBuffers: 1,
      mBuffers: AudioBuffer(
        mNumberChannels: 1, mDataByteSize: frames * 4, mData: UnsafeMutableRawPointer(samples)))
    let status = AudioUnitRender(unit, flags, time, element, frames, &list)
    guard status == noErr else { return status }
    if ring.write(samples, Int(frames)) { heard() }
    return noErr
  }
}
