import AVFoundation
import QuartzCore
import CoreVideo
import Foundation
import mpx_core
import os.log

#if os(iOS)
  import Flutter
#elseif os(macOS)
  import FlutterMacOS
#endif

/// One AVPlayer drawing into a Flutter texture, or none for sound alone: then
/// no frame is asked for, and AVFoundation decodes none.
///
/// Frames come out of an `AVPlayerItemVideoOutput` as IOSurface-backed BGRA
/// buffers with BT.709 colour properties: AVFoundation converts (and tone
/// maps HDR) on the GPU, and the engine wraps the buffer without a copy.
/// NV12 is never handed over, since the engine converts it as BT.601. The
/// track's rotation is baked in by a video composition, so the texture is
/// upright and `quarterTurns` is always 0. A player created with an effect
/// chain has a compositor of its own there instead, which draws the colour
/// changes too ([attachEffects]); any other has none of it.
///
/// Every method runs on the main thread. State goes to Dart as whole
/// snapshots through [report] on each change and every 100 ms while playing;
/// Dart extrapolates the playhead in between and slews it onto each report.
/// The players' lifecycle in the system log, at debug level, under the
/// `mpx_player` category: what a failure seen only on a device is traced by.
enum MpxPlayerLog {
  static let log = OSLog(subsystem: "dev.mpx.player", category: "mpx_player")

  static func debug(_ message: String) {
    os_log("%{public}@", log: log, type: .debug, message)
  }
}

final class MpxPlayer: NSObject, FlutterTexture {
  let id: Int64
  private(set) var textureId: Int64 = 0
  let player = AVPlayer()

  private let item: AVPlayerItem
  /// Whether it keeps playing while the app is in the background.
  let playsInBackground: Bool

  // Nil for sound alone, as is [link].
  private let output: AVPlayerItemVideoOutput?
  // Nil for a file on the device, which AVFoundation reads itself.
  private let loader: MpxResourceLoader?
  private let registry: FlutterTextureRegistry
  private let report: (NativePlayerSnapshot) -> Void
  private var link: MpxDisplayLink?
  private var volume: MpxVolume!
  #if os(macOS)
    private lazy var device = MpxOutputDevice { [weak self] id in
      self?.player.audioOutputDeviceUniqueID = id
    }
  #endif

  // The effect chain: whether the player has one, what it draws, and the
  // drawing its compositor reads once the video's track is known.
  private let hasEffects: Bool
  private var tone: MpxVideoTone?
  private var drawing: MpxVideoDrawing?
  // Whether frames drawn ahead may have an older tone, and the seek that has
  // them drawn again.
  private var toneChanged = false
  private var freshSeek: Int64?

  // The sound as the arbiter's hand knows it, and whether the hand paused it
  // ahead of the host's word: then nothing here starts it again.
  private var soundOutput: Int64 = 0
  private let silenceLock = NSLock()
  private var silenced = false

  // Settings the host asked for.
  private var playing: Bool
  private var speed: Double
  private var looping: Bool

  // Where the player stands.
  private var prepared = false
  private var ended = false
  private var failure: String?
  private var firstFrame = false
  private var startAtUs: Int64
  private var seekId: Int64
  private var latestSeek: Int64 = 0
  // Where the latest seek goes, until it is there.
  private var seekTarget: Int64?
  // The same as it was asked of the player, and the id it answers to.
  private var seekTime: CMTime?
  private var seekWish: Int64?
  // Whether the player ran since a seek last arrived, and how long the slowest
  // one took: see [release(_:to:)].
  private var hasRun = false
  private var slowestSeek: TimeInterval = 0
  // The seek that went aside, whose own request ends unfinished.
  private var releasedSeek: Int64?
  private var disposed = false

  // The newest frame, handed to the engine's raster thread.
  private let frameLock = NSLock()
  private var frame: CVPixelBuffer?
  // Display-link ticks left before an idle (paused) player stops looking
  // for frames: a seek or a pause still has a frame to show.
  private var idleTicks = 0
  // The time of the newest frame, and whether the texture stands still on it:
  // a paused player's does from the first tick that finds no other frame. A
  // player with effects only.
  private var frameUs: Int64?
  private var standing = false

  private var observations: [NSKeyValueObservation] = []
  private var timeObserver: Any?
  private var endObserver: NSObjectProtocol?

  init?(
    id: Int64, source: NativePlayerSource, settings: NativePlayerSettings,
    registry: FlutterTextureRegistry, report: @escaping (NativePlayerSnapshot) -> Void
  ) {
    let file = source.fileUrl.flatMap { URL(string: $0) }
    let api = HbcReaderApi(address: source.readerApi)
    let cached = MpxResourceLoader.url(forKey: source.cacheKey)
    if file == nil && (api == nil || cached == nil) { return nil }
    self.id = id
    self.registry = registry
    self.report = report
    playing = settings.playing
    speed = settings.speed
    looping = settings.looping
    startAtUs = max(0, settings.startAtUs)
    seekId = settings.seekId
    hasEffects = settings.effects
    playsInBackground = settings.playsInBackground
    MpxPlayerTrace.mark("create", id)
    let asset: AVURLAsset
    if let file {
      // A file on the device (a library item's) is read in place.
      loader = nil
      asset = AVURLAsset(url: file)
    } else {
      let loader = MpxResourceLoader(
        api: api!, key: source.cacheKey, mimeType: source.mimeType, traceId: id)
      self.loader = loader
      asset = AVURLAsset(url: cached!)
      asset.resourceLoader.setDelegate(loader, queue: loader.queue)
    }
    item = AVPlayerItem(asset: asset)
    // A player that has not played yet buffers only enough for its first
    // frame and a short start; the cap is lifted at the first play
    // (liftPreparedBuffer). AVPlayer has no byte cap: the duration stands
    // for both.
    if settings.preparedBufferMs > 0 && !settings.playing {
      item.preferredForwardBufferDuration = Double(settings.preparedBufferMs) / 1000
    }
    output = !settings.hasPicture ? nil : AVPlayerItemVideoOutput(outputSettings: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
      AVVideoColorPropertiesKey: [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
      ],
    ])
    super.init()
    if let output {
      link = MpxDisplayLink { [weak self] in self?.tick() }
      textureId = registry.register(self)
      item.add(output)
    }
    volume = MpxVolume(Float(settings.volume)) { [player] in player.volume = $0 }
    player.actionAtItemEnd = .pause
    soundOutput = MpxSoundOutputs.add(pause: { [weak self] in self?.pauseAhead() })
    observe()
    if hasEffects {
      setTone(settings.tone)
      attachEffects(over: asset)
    } else {
      if output != nil { applyRotation(of: asset) }
      player.replaceCurrentItem(with: item)
    }
    MpxPlayerTrace.mark("prepare", id)
    report(snapshot())
  }

  // --- Commands --------------------------------------------------------------

  func play() {
    MpxPlayerLog.debug("player \(id) play")
    playing = true
    setSilenced(false)
    liftPreparedBuffer()
    guard prepared, failure == nil else { return report(snapshot()) }
    if ended {
      ended = false
      performSeek(toUs: 0, id: nil)
    }
    if !dropFramesAhead() { run() }
    wake()
    report(snapshot())
  }

  // AVFoundation composes frames about a third of a second ahead, and those of
  // a paused player are drawn already when its tone changes: played on, they
  // would show the older one. Only a seek has them drawn again, so the player
  // is sought to the frame it stands on and starts from there. Whether it
  // waits for that.
  private func dropFramesAhead() -> Bool {
    if toneChanged {
      let at = standing ? frameUs : nil
      performSeek(toUs: seekTarget ?? at ?? playheadUs, id: nil)
      freshSeek = latestSeek
    }
    return waitsForFrames
  }

  private var waitsForFrames: Bool { seekTarget != nil && freshSeek == latestSeek }

  // From the first play on, the item buffers as AVPlayer chooses.
  private func liftPreparedBuffer() {
    if item.preferredForwardBufferDuration != 0 {
      item.preferredForwardBufferDuration = 0
    }
  }

  func pause() {
    MpxPlayerLog.debug("player \(id) pause")
    playing = false
    setSilenced(false)
    player.pause()
    wake()
    report(snapshot())
  }

  func seek(toUs us: Int64, id: Int64) {
    MpxPlayerLog.debug("player \(self.id) seek \(us / 1000) ms")
    guard prepared else {
      // Not ready yet: the start seek takes it.
      startAtUs = max(0, us)
      seekId = id
      return
    }
    performSeek(toUs: us, id: id)
  }

  func setSpeed(_ value: Double) {
    MpxPlayerLog.debug("player \(id) speed \(value)")
    speed = value
    if prepared && playing && failure == nil && !waitsForFrames { run() }
    report(snapshot())
  }

  func setLooping(_ value: Bool) {
    looping = value
    report(snapshot())
  }

  func setVolume(_ value: Double, overMs: Int64) {
    volume.go(to: Float(value), over: Double(overMs) / 1000)
  }

  /// Sends the sound to a device of the Mac, or with nil to the system's own
  /// choice. iOS routes the app's sound as a whole.
  func setOutputDevice(_ id: String?) {
    #if os(macOS)
      device.choose(id)
    #endif
  }

  /// What the effect chain draws from its next frame on. The compositor reads
  /// it on every frame, so nothing is set up anew; while paused the frame
  /// shown stays.
  func setTone(_ value: NativeTone?) {
    guard hasEffects else { return }
    do {
      tone = try value.map {
        try MpxVideoTone(values: $0.values.data, curves: $0.curves?.data)
      }
      drawing?.tone = tone
      toneChanged = true
      // Told to play a moment ago, it still stands: what comes next must not
      // be of the older tone.
      if playing && prepared && !ended && failure == nil && (standing || waitsForFrames) {
        player.rate = 0
        if !dropFramesAhead() { run() }
        wake()
      }
    } catch {
      NSLog("mpx_player: player %lld cannot draw a tone: %@", id, error.localizedDescription)
    }
  }

  func dispose() {
    MpxPlayerLog.debug("player \(id) release")
    if disposed { return }
    disposed = true
    MpxSoundOutputs.remove(soundOutput)
    link?.stop()
    loader?.close()
    observations.forEach { $0.invalidate() }
    observations = []
    if let timeObserver { player.removeTimeObserver(timeObserver) }
    if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    player.pause()
    player.replaceCurrentItem(with: nil)
    if output != nil { registry.unregisterTexture(textureId) }
    frameLock.lock()
    frame = nil
    frameLock.unlock()
  }

  // --- FlutterTexture --------------------------------------------------------

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    frameLock.lock()
    defer { frameLock.unlock() }
    guard let frame else { return nil }
    return Unmanaged.passRetained(frame)
  }

  // --- Internals -------------------------------------------------------------

  private func performSeek(toUs us: Int64, id: Int64?) {
    let duration = durationUs ?? Int64.max
    let target = min(max(0, us), duration)
    let time = frameTime(at: CMTime(value: target, timescale: 1_000_000))
    let mayStick = hasRun && player.rate == 0 && item.videoComposition != nil
    if mayStick, !toneChanged, seekTime == time {
      // On its way there. Asked again for a frame it is stuck on, the player
      // says at once that it is there, and shows the older one.
      seekWish = id
      return
    }
    if target < duration { ended = false }
    latestSeek += 1
    let mine = latestSeek
    seekTarget = target
    seekTime = time
    seekWish = id
    // What is drawn from here on has the tone of now.
    toneChanged = false
    ask(for: time) { [weak self] finished in
      if !finished, self?.releasedSeek == mine { return }
      self?.arrive(mine, finished)
    }
    if mayStick {
      after(longSeek) { [weak self] in
        guard let self, self.latestSeek == mine, self.seekTarget != nil else { return }
        self.release(mine, to: time)
      }
    }
  }

  private func ask(for time: CMTime, _ done: @escaping (Bool) -> Void) {
    let start = CACurrentMediaTime()
    player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
      DispatchQueue.main.async {
        guard let self, !self.disposed else { return }
        if finished, self.player.rate == 0 {
          self.slowestSeek = max(self.slowestSeek, CACurrentMediaTime() - start)
        }
        done(finished)
      }
    }
  }

  private func arrive(_ seek: Int64, _ finished: Bool) {
    // A newer seek replaced this one; its own completion reports.
    guard seek == latestSeek else { return }
    seekTarget = nil
    seekTime = nil
    guard finished else { return }
    hasRun = false
    if let id = seekWish { seekId = max(seekId, id) }
    if playing && !ended { run() }
    wake()
    report(snapshot())
  }

  // How long a seek may take before it is held to be stuck. On a Mac most take
  // 20 to 130 ms, those of a large video with few key frames more.
  private var longSeek: TimeInterval { max(0.3, 2 * slowestSeek) }

  // While a player with a video composition runs, frames are read ahead. When
  // it is paused then and sought to one certain frame, some forty ahead,
  // AVFoundation asks the compositor for nothing and the seek never ends, until
  // the player runs or goes to another frame. Neither a tolerance nor a time
  // beside it in the same frame helps, so it goes to the frame before and from
  // there to `time`.
  private func release(_ seek: Int64, to time: CMTime) {
    guard player.rate == 0, let frame = item.videoComposition?.frameDuration else { return }
    MpxPlayerLog.debug("player \(id) seek \(seek) is stuck")
    releasedSeek = seek
    var isBack = false
    let back = { [weak self] in
      guard let self, !isBack, seek == self.latestSeek else { return }
      isBack = true
      // It plays meanwhile, and so is not stuck.
      guard self.player.rate == 0 else { return self.arrive(seek, true) }
      self.ask(for: time) { self.arrive(seek, $0) }
    }
    ask(for: time >= frame ? time - frame : time + frame) { _ in back() }
    // Of a seek that was only slow, the frame beside may be the one.
    after(longSeek, back)
  }

  private func after(_ delay: TimeInterval, _ call: @escaping () -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
      if self?.disposed == false { call() }
    }
  }

  private func run() {
    silenceLock.lock()
    defer { silenceLock.unlock() }
    guard !silenced else { return }
    hasRun = true
    player.rate = Float(speed)
  }

  // A system event the arbiter armed: the sound stops now, on whatever thread
  // this is. The host's wish to play stays; its word follows.
  private func pauseAhead() {
    silenceLock.lock()
    silenced = true
    player.pause()
    silenceLock.unlock()
  }

  private func setSilenced(_ value: Bool) {
    silenceLock.lock()
    silenced = value
    silenceLock.unlock()
  }

  // Between two frames a paused player with a video composition draws now the
  // one, now the other, and names the time asked for as the frame's. So it is
  // asked for the frame that shows there, by its own time. Only of a file: its
  // samples are looked up at once, which must not wait for a network.
  private func frameTime(at time: CMTime) -> CMTime {
    guard drawing != nil, !playing, #available(iOS 16.0, macOS 10.15, *),
      (item.asset as? AVURLAsset)?.url.isFileURL == true,
      let track = item.asset.tracks(withMediaType: .video).first
    else { return time }
    #if os(macOS)
      // iOS has no such question: there a track without cursors gives none.
      guard track.canProvideSampleCursors else { return time }
    #endif
    return MpxVideoCompositor.frameTime(at: time, in: track)
  }

  private func observe() {
    observations = [
      item.observe(\.status, options: [.new]) { [weak self] _, _ in
        DispatchQueue.main.async { self?.statusChanged() }
      },
      item.observe(\.presentationSize, options: [.new]) { [weak self] _, _ in
        DispatchQueue.main.async { self?.changed() }
      },
      item.observe(\.loadedTimeRanges, options: [.new]) { [weak self] _, _ in
        DispatchQueue.main.async { self?.changed() }
      },
      player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
        DispatchQueue.main.async { self?.changed() }
      },
    ]
    timeObserver = player.addPeriodicTimeObserver(
      forInterval: CMTime(value: 1, timescale: 10), queue: .main
    ) { [weak self] _ in
      guard let self, self.player.timeControlStatus == .playing else { return }
      self.report(self.snapshot())
    }
    endObserver = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
    ) { [weak self] _ in self?.reachedEnd() }
  }

  private func statusChanged() {
    guard !disposed else { return }
    switch item.status {
    case .readyToPlay where !prepared:
      startPlaying()
    case .failed:
      failure = item.error?.localizedDescription ?? "The player item failed"
      // The whole error and its underlying one go to the log: the snapshot
      // carries one line to Dart, and a failure seen only on a device needs
      // its cause.
      let error = item.error as NSError?
      let underlying = error?.userInfo[NSUnderlyingErrorKey] as? NSError
      NSLog(
        "mpx_player: player %lld failed: %@ (underlying: %@)",
        id, String(describing: error), String(describing: underlying)
      )
      link?.stop()
      report(snapshot())
    default:
      changed()
    }
  }

  // Ready: seek to the start, then report ready and follow the play wish.
  private func startPlaying() {
    let finish = { [weak self] in
      guard let self, !self.disposed, self.failure == nil else { return }
      MpxPlayerTrace.mark("ready", self.id)
      self.prepared = true
      if self.playing { self.run() }
      self.wake()
      self.report(self.snapshot())
    }
    guard startAtUs > 0 else { return finish() }
    let duration = durationUs ?? Int64.max
    player.seek(
      to: frameTime(at: CMTime(value: min(startAtUs, duration), timescale: 1_000_000)),
      toleranceBefore: .zero, toleranceAfter: .zero
    ) { _ in DispatchQueue.main.async(execute: finish) }
  }

  private func reachedEnd() {
    guard !disposed else { return }
    if looping {
      performSeek(toUs: 0, id: nil)
      return
    }
    ended = true
    report(snapshot())
  }

  private func changed() {
    guard !disposed else { return }
    report(snapshot())
  }

  private func wake() {
    idleTicks = 30
    link?.start()
  }

  private func tick() {
    guard !disposed, let output else { return }
    let now = output.itemTime(forHostTime: CACurrentMediaTime())
    var shownAt = CMTime.invalid
    var hasNews = false
    let buffer =
      !waitsForFrames && output.hasNewPixelBuffer(forItemTime: now)
      ? output.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: &shownAt) : nil
    if let buffer {
      frameLock.lock()
      frame = buffer
      frameLock.unlock()
      registry.textureFrameAvailable(textureId)
      if !firstFrame {
        MpxPlayerTrace.mark("first-frame", id)
        firstFrame = true
        hasNews = true
      }
    }
    if hasEffects { hasNews = follow(frameAt: buffer == nil ? nil : shownAt) || hasNews }
    if hasNews { report(snapshot()) }
    if player.timeControlStatus == .paused {
      idleTicks -= 1
      if idleTicks <= 0 { link?.stop() }
    }
  }

  // Takes the time of a new frame, or nil when this tick found none. Returns
  // whether Dart is to be told: where a paused player's texture stands, and
  // that a playing one's moves again, not each frame in between.
  private func follow(frameAt time: CMTime?) -> Bool {
    let moves = playing && !ended
    guard let time else {
      if moves || standing || frameUs == nil { return false }
      standing = true
      return true
    }
    let shown = time.isNumeric ? time : player.currentTime()
    // Rounded up: a time cut to the microsecond below names the frame before.
    frameUs =
      CMTimeConvertScale(
        shown, timescale: 1_000_000, method: .roundTowardPositiveInfinity
      ).value
    if moves {
      defer { standing = false }
      return standing
    }
    // Of a texture that moved until now this may not be the last frame.
    return standing
  }

  // Bakes the track's rotation into the frames through a video composition,
  // so the texture comes out upright.
  private func applyRotation(of asset: AVURLAsset) {
    asset.loadValuesAsynchronously(forKeys: ["tracks", "duration"]) { [weak self] in
      DispatchQueue.main.async {
        guard let self, !self.disposed,
          asset.statusOfValue(forKey: "tracks", error: nil) == .loaded,
          let track = asset.tracks(withMediaType: .video).first
        else { return }
        let transform = track.preferredTransform
        if transform.isIdentity { return }
        let natural = CGRect(origin: .zero, size: track.naturalSize)
        let turned = natural.applying(transform)
        let upright = transform.concatenating(
          CGAffineTransform(translationX: -turned.minX, y: -turned.minY))
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layer.setTransform(upright, at: .zero)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: asset.duration)
        instruction.layerInstructions = [layer]
        let composition = AVMutableVideoComposition()
        composition.instructions = [instruction]
        composition.renderSize = turned.size
        let fps = track.nominalFrameRate > 0 ? track.nominalFrameRate : 30
        composition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps.rounded()))
        self.item.videoComposition = composition
      }
    }
  }

  // Gives the item the compositor that draws the effects, and only then the
  // player the item: a composition set later would leave the first frames
  // without it. The compositor turns the frames upright as well.
  private func attachEffects(over asset: AVURLAsset) {
    asset.loadValuesAsynchronously(forKeys: ["tracks"]) { [weak self] in
      DispatchQueue.main.async {
        guard let self, !self.disposed else { return }
        if asset.statusOfValue(forKey: "tracks", error: nil) == .loaded,
          let track = asset.tracks(withMediaType: .video).first
        {
          do {
            let shape = MpxVideoTrack(track)
            let drawing = try MpxVideoDrawing(map: MpxVideoFrameMap(of: shape), tone: self.tone)
            self.item.videoComposition = try MpxVideoCompositor.composition(
              over: shape, drawing: drawing, size: shape.uprightSize)
            self.drawing = drawing
          } catch {
            // It plays on without them, as any other player.
            NSLog(
              "mpx_player: player %lld has no effect chain: %@",
              self.id, error.localizedDescription)
            self.applyRotation(of: asset)
          }
        }
        // A source that did not load fails as an item does without effects.
        self.player.replaceCurrentItem(with: self.item)
      }
    }
  }

  private var durationUs: Int64? {
    let duration = item.duration
    guard duration.isNumeric, duration.seconds > 0 else { return nil }
    return CMTimeConvertScale(duration, timescale: 1_000_000, method: .roundHalfAwayFromZero)
      .value
  }

  private var playheadUs: Int64 {
    let time = player.currentTime()
    guard time.isNumeric else { return 0 }
    return max(
      0, CMTimeConvertScale(time, timescale: 1_000_000, method: .roundHalfAwayFromZero).value)
  }

  private func snapshot() -> NativePlayerSnapshot {
    let phase: NativePlayerPhase
    if failure != nil {
      phase = .failed
    } else if !prepared {
      phase = .preparing
    } else if ended {
      phase = .ended
    } else if playing && player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
      phase = .buffering
    } else {
      phase = .ready
    }
    let positionUs: Int64
    if !prepared {
      positionUs = startAtUs
    } else if ended, let durationUs {
      positionUs = durationUs
    } else {
      positionUs = playheadUs
    }
    var buffered: [Int64] = []
    for value in item.loadedTimeRanges {
      let range = value.timeRangeValue
      guard range.start.isNumeric, range.duration.isNumeric else { continue }
      buffered.append(Int64(range.start.seconds * 1_000_000))
      buffered.append(Int64(range.end.seconds * 1_000_000))
    }
    let size = output == nil ? .zero : item.presentationSize
    let failed = failure != nil
    return NativePlayerSnapshot(
      playerId: id,
      phase: phase,
      positionUs: positionUs,
      sampledAtUs: Int64(CACurrentMediaTime() * 1_000_000),
      advancing: prepared && !failed && player.timeControlStatus == .playing,
      quarterTurns: 0,
      firstFrameRendered: firstFrame && !failed,
      buffered: failed ? [] : buffered,
      seekId: seekId,
      soundOutput: soundOutput,
      durationUs: failed ? nil : durationUs,
      width: size.width > 0 && !failed ? Int64(size.width) : nil,
      height: size.height > 0 && !failed ? Int64(size.height) : nil,
      textureId: failed || output == nil ? nil : textureId,
      error: failure,
      failedCodec: nil,
      standingAtUs: standing && !failed ? frameUs : nil
    )
  }
}

