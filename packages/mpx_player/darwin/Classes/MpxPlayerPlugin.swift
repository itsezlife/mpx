import AVFoundation
import Foundation
import VideoToolbox

#if os(iOS)
  import Flutter
#elseif os(macOS)
  import FlutterMacOS
#endif

/// The Apple side of `mpx_player`: AVPlayers drawing into Flutter textures,
/// driven by `NativePlayerBackend` over the Pigeon channel.
public class MpxPlayerPlugin: NSObject, FlutterPlugin, PlayerHostApi {
  private let registry: FlutterTextureRegistry
  private let flutter: PlayerFlutterApi
  private var players: [Int64: MpxPlayer] = [:]
  private var nextId: Int64 = 1
  private var pictureInPicture: MpxPictureInPicture!
  private var sounds: [Int64: MpxForeignSound] = [:]
  // The platform's still extractor, served on its own channel.
  let stills = MpxStillExtractor()
  // The platform's frame readers, served on their own channel.
  let frames = MpxFrameReaders()
  // The system's media controls, on their own channel.
  private let nowPlaying: MpxNowPlayingChannel

  init(registry: FlutterTextureRegistry, messenger: FlutterBinaryMessenger) {
    self.registry = registry
    flutter = PlayerFlutterApi(binaryMessenger: messenger)
    nowPlaying = MpxNowPlayingChannel(messenger: messenger)
    super.init()
    pictureInPicture = MpxPictureInPicture { [weak self] id, active, dismissed in
      self?.flutter.onPictureInPictureChange(
        playerId: id, active: active, dismissed: dismissed
      ) { _ in }
    }
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
      let messenger = registrar.messenger()
      let registry = registrar.textures()
    #elseif os(macOS)
      let messenger = registrar.messenger
      let registry = registrar.textures
    #endif
    let plugin = MpxPlayerPlugin(registry: registry, messenger: messenger)
    PlayerHostApiSetup.setUp(binaryMessenger: messenger, api: plugin)
    PlayerStillHostApiSetup.setUp(binaryMessenger: messenger, api: plugin.stills)
    PlayerFrameHostApiSetup.setUp(binaryMessenger: messenger, api: plugin.frames)
    registrar.publish(plugin)
  }

  public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    stills.dispose()
    nowPlaying.close()
    try? reset()
  }

  // --- Players ---------------------------------------------------------------

  func reset() throws {
    pictureInPicture.stop()
    for player in players.values { player.dispose() }
    players = [:]
    // Their players went with the isolate that made them.
    for sound in sounds.values { sound.close() }
    sounds = [:]
    frames.closeAll()
  }

  func create(source: NativePlayerSource, settings: NativePlayerSettings) throws -> Int64 {
    let id = nextId
    nextId += 1
    let report: (NativePlayerSnapshot) -> Void = { [weak self] snapshot in
      self?.flutter.onSnapshot(snapshot: snapshot) { _ in }
    }
    guard
      let player = MpxPlayer(
        id: id, source: source, settings: settings, registry: registry, report: report)
    else {
      throw PigeonError(
        code: "unreadable",
        message: "The bytes cache reader table is missing or of an older version.",
        details: nil)
    }
    players[id] = player
    return id
  }

  func play(playerId: Int64) throws { players[playerId]?.play() }

  func pause(playerId: Int64) throws { players[playerId]?.pause() }

  func seekTo(playerId: Int64, positionUs: Int64, seekId: Int64) throws {
    players[playerId]?.seek(toUs: positionUs, id: seekId)
  }

  func setSpeed(playerId: Int64, speed: Double) throws { players[playerId]?.setSpeed(speed) }

  func setLooping(playerId: Int64, looping: Bool) throws {
    players[playerId]?.setLooping(looping)
  }

  func setVolume(playerId: Int64, volume: Double, overMs: Int64) throws {
    players[playerId]?.setVolume(volume, overMs: overMs)
  }

  func setOutputDevice(playerId: Int64, deviceId: String?) throws {
    players[playerId]?.setOutputDevice(deviceId)
  }

  // AVPlayer gives nobody its sound.
  func setSoundTap(playerId: Int64, samples: Int64, everyMs: Int64) throws {}

  func setTone(playerId: Int64, tone: NativeTone?) throws { players[playerId]?.setTone(tone) }

  func dispose(playerId: Int64) throws {
    pictureInPicture.playerDisposed(playerId)
    players.removeValue(forKey: playerId)?.dispose()
  }

  // --- Probe -----------------------------------------------------------------

  /// Apple names no decoder-instance limit, so the counts stay 0 (unknown)
  /// and the budget gates on the device class alone. AVPlayer opens
  /// progressive MP4 and QuickTime and the usual sound files here (no WebM, no
  /// Ogg, no HLS through the cache).
  func probe() throws -> NativeDeviceProbe {
    let codecs: [(String, CMVideoCodecType)] = [
      ("video/avc", kCMVideoCodecType_H264),
      ("video/hevc", kCMVideoCodecType_HEVC),
      ("video/av01", kCMVideoCodecType_AV1),
    ]
    let memory = ProcessInfo.processInfo.physicalMemory
    return NativeDeviceProbe(
      lowRam: memory < 2 << 30,
      totalMemoryBytes: Int64(memory),
      cpuCount: Int64(ProcessInfo.processInfo.activeProcessorCount),
      memoryClassMb: 0,
      decoders: codecs.map { mime, type in
        NativeDecoderInfo(
          mimeType: mime, hardware: VTIsHardwareDecodeSupported(type), maxInstances: 0)
      },
      containers: [
        "video/mp4", "video/quicktime", "video/x-m4v",
        "audio/mpeg", "audio/mp3", "audio/mp4", "audio/m4a", "audio/x-m4a", "audio/aac",
        "audio/flac", "audio/x-flac", "audio/wav", "audio/x-wav", "audio/aiff", "audio/x-aiff",
      ],
      failedCodecs: [])
  }

  // --- Picture in picture ----------------------------------------------------

  func isPictureInPictureSupported() throws -> Bool { MpxPictureInPicture.isSupported }

  func startPictureInPicture(playerId: Int64) throws {
    if let player = players[playerId] { pictureInPicture.start(player) }
  }

  func stopPictureInPicture() throws { pictureInPicture.stop() }

  // --- Outputs of other players ----------------------------------------------

  func addSoundOutput(pause: Int64, release: Int64, player: Int64) throws -> Int64 {
    guard let sound = MpxForeignSound(pause: pause, release: release, player: player) else {
      throw PigeonError(code: "no player", message: "An address is 0.", details: nil)
    }
    sounds[sound.id] = sound
    return sound.id
  }

  func removeSoundOutput(output: Int64) throws {
    sounds.removeValue(forKey: output)?.close()
  }
}
