// The generated host API's own fields carry the generator's names.
// ignore_for_file: non_constant_identifier_names
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:mpx_player/src/native/player_messages.g.dart';

/// The platform side of the native backend, simulated: each player prepares
/// a 20 s, 640x360 clip a microtask after it is created, unless its cache
/// key is in [unplayable] (fails) or its codec is in [brokenCodecs] (fails
/// with that codec's decoder).
final class SimulatedHost implements PlayerHostApi {
  SimulatedHost({
    this.unplayable = const {},
    this.decoderBusy = const {},
    this.brokenCodecs = const {},
    this.codecOf = const {},
    this.probeResult,
  });

  final Set<String> unplayable;

  /// Cache keys whose decoder would not start for want of a free one, the
  /// format being one the device plays.
  final Set<String> decoderBusy;
  final Set<String> brokenCodecs;

  /// The codec each cache key's bytes are in, as the platform would find.
  final Map<String, String> codecOf;
  final NativeDeviceProbe? probeResult;

  late PlayerFlutterApi receiver;

  /// The platform's clock in microseconds, stamped on each snapshot.
  int Function() now = () => 0;

  static const int durationUs = 20 * 1000 * 1000;

  final Map<int, SimulatedPlayer> players = {};
  final List<String> calls = [];
  final Completer<void> _hold = Completer<void>()..complete();
  Completer<void>? createGate;

  /// Thrown by the next create calls, standing for a platform that cannot
  /// make a player; null for none.
  Error? createError;
  int _nextId = 1;
  bool pictureInPictureSupported = true;

  /// The outputs made known: what pauses and what releases which player.
  final Map<int, (int, int, int)> soundOutputs = {};

  /// Players created and not disposed.
  Iterable<SimulatedPlayer> get live =>
      players.values.where((player) => !player.disposed);

  @override
  BinaryMessenger? get pigeonVar_binaryMessenger => null;

  @override
  String get pigeonVar_messageChannelSuffix => '';

  @override
  Future<void> reset() async => calls.add('reset');

  @override
  Future<int> create(
    NativePlayerSource source,
    NativePlayerSettings settings,
  ) async {
    await (createGate?.future ?? _hold.future);
    final error = createError;
    if (error != null) throw error;
    final id = _nextId++;
    final player = SimulatedPlayer(this, id, source, settings);
    players[id] = player;
    calls.add('create ${source.cacheKey}');
    scheduleMicrotask(player.prepared);
    return id;
  }

  @override
  Future<void> play(int playerId) async => players[playerId]?.play();

  @override
  Future<void> pause(int playerId) async => players[playerId]?.pause();

  @override
  Future<void> seekTo(int playerId, int positionUs, int seekId) async =>
      players[playerId]?.seek(positionUs, seekId);

  @override
  Future<void> setSpeed(int playerId, double speed) async =>
      players[playerId]?.speed = speed;

  @override
  Future<void> setLooping(int playerId, bool looping) async =>
      players[playerId]?.looping = looping;

  @override
  Future<void> setVolume(int playerId, double volume, int overMs) async {
    calls.add('setVolume $playerId $volume $overMs');
    players[playerId]?.volume = volume;
  }

  @override
  Future<void> setOutputDevice(int playerId, String? deviceId) async {
    calls.add('setOutputDevice $playerId $deviceId');
    players[playerId]?.outputDevice = deviceId;
  }

  @override
  Future<void> setSoundTap(int playerId, int samples, int everyMs) async {
    calls.add('setSoundTap $playerId $samples $everyMs');
    players[playerId]?.tapped = samples;
  }

  /// Every player that plays sounds for a moment.
  void sound() {
    for (final player in live.toList()) {
      if (!player.settings.tapsSound || !player.playing || player.tapped == 0) {
        continue;
      }
      receiver.onSound(player.id, Uint8List(player.tapped * 2));
    }
  }

  @override
  Future<void> setTone(int playerId, NativeTone? tone) async {
    calls.add('setTone $playerId');
    players[playerId]?.tone = tone;
  }

  @override
  Future<void> dispose(int playerId) async {
    players[playerId]?.disposed = true;
    calls.add('dispose $playerId');
  }

  @override
  Future<NativeDeviceProbe> probe() async =>
      probeResult ??
      NativeDeviceProbe(
        lowRam: false,
        totalMemoryBytes: 8 << 30,
        cpuCount: 8,
        memoryClassMb: 256,
        decoders: [],
        containers: [],
        failedCodecs: [],
      );

  @override
  Future<bool> isPictureInPictureSupported() async => pictureInPictureSupported;

  @override
  Future<void> startPictureInPicture(int playerId) async =>
      receiver.onPictureInPictureChange(playerId, true, false);

  @override
  Future<void> stopPictureInPicture() async {
    for (final player in live) {
      receiver.onPictureInPictureChange(player.id, false, false);
    }
  }

  @override
  Future<int> addSoundOutput(int pause, int release, int player) async {
    final id = 500 + soundOutputs.length;
    soundOutputs[id] = (pause, release, player);
    return id;
  }

  @override
  Future<void> removeSoundOutput(int output) async {
    calls.add('removeSoundOutput $output');
    soundOutputs.remove(output);
  }

  /// The user closes the window of [playerId].
  void dismissPictureInPicture(int playerId) =>
      receiver.onPictureInPictureChange(playerId, false, true);
}

/// One simulated platform player.
final class SimulatedPlayer {
  SimulatedPlayer(this.host, this.id, this.source, this.settings)
    : positionUs = settings.startAtUs,
      seekId = settings.seekId,
      playing = settings.playing,
      speed = settings.speed,
      looping = settings.looping,
      volume = settings.volume,
      tone = settings.tone;

  final SimulatedHost host;
  final int id;
  final NativePlayerSource source;

  /// What the player was created with.
  final NativePlayerSettings settings;
  int positionUs;
  int seekId;
  bool playing;
  double speed;
  bool looping;
  double volume;
  String? outputDevice;

  /// How many samples of its sound are told; 0 for none.
  int tapped = 0;

  /// What its effect chain draws.
  NativeTone? tone;
  bool disposed = false;
  NativePlayerPhase phase = NativePlayerPhase.preparing;

  void prepared() {
    if (disposed) return;
    final codec = host.codecOf[source.cacheKey];
    if (host.unplayable.contains(source.cacheKey)) {
      phase = NativePlayerPhase.failed;
      return report(error: 'cannot open');
    }
    if (host.decoderBusy.contains(source.cacheKey)) {
      phase = NativePlayerPhase.failed;
      return report(error: 'ERROR_CODE_DECODER_INIT_FAILED: no instance');
    }
    if (codec != null && host.brokenCodecs.contains(codec)) {
      phase = NativePlayerPhase.failed;
      return report(error: 'decoder failed', failedCodec: codec);
    }
    positionUs = positionUs.clamp(0, SimulatedHost.durationUs);
    phase = NativePlayerPhase.ready;
    report();
  }

  int get soundOutput => 1000 + id;

  /// Whether the platform paused it by itself.
  bool isPausedAhead = false;

  void pauseAhead() {
    isPausedAhead = true;
    report();
  }

  /// The frame its picture stands on, in the next reports.
  int? standingAtUs;

  void play() {
    playing = true;
    isPausedAhead = false;
    if (phase == NativePlayerPhase.ended) {
      positionUs = 0;
      phase = NativePlayerPhase.ready;
    }
    report();
  }

  void pause() {
    playing = false;
    isPausedAhead = false;
    report();
  }

  void seek(int us, int id) {
    positionUs = us.clamp(0, SimulatedHost.durationUs);
    seekId = id;
    if (phase == NativePlayerPhase.preparing) return;
    report();
  }

  void report({String? error, String? failedCodec}) {
    if (disposed) return;
    final failed = phase == NativePlayerPhase.failed;
    final hasPicture = settings.hasPicture && !failed;
    host.receiver.onSnapshot(
      NativePlayerSnapshot(
        playerId: id,
        phase: phase,
        positionUs: positionUs,
        sampledAtUs: host.now(),
        advancing:
            playing && !isPausedAhead && phase == NativePlayerPhase.ready,
        quarterTurns: 0,
        firstFrameRendered: hasPicture,
        buffered: failed ? [] : [0, SimulatedHost.durationUs],
        seekId: seekId,
        soundOutput: soundOutput,
        durationUs: failed ? null : SimulatedHost.durationUs,
        width: hasPicture ? 640 : null,
        height: hasPicture ? 360 : null,
        textureId: hasPicture ? 100 + id : null,
        error: error,
        failedCodec: failedCodec,
        standingAtUs: standingAtUs,
      ),
    );
  }
}
