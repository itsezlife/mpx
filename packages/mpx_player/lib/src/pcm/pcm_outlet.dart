import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/native/player_messages.g.dart';
import 'package:mpx_player/src/pcm/pcm_player.dart';
import 'package:mpx_player/src/pcm/pcm_sound_output.dart';

/// A [PcmPlayer] and where it is heard: an output of its own, or the one the
/// whole app has.
abstract interface class PcmOutlet {
  /// The player. It is played and paused here, not by itself.
  PcmPlayer get player;

  /// What happens to the player by itself, [PcmPlayerEvent.heard] by what is
  /// known of where it is heard. A broadcast stream.
  Stream<PcmPlayerEvent> get events;

  /// What native code knows its sound by; no other has the same.
  int get id;

  /// Has the player heard from where it stands. [onUnheard] is called when that
  /// ends for want of an output, and the player stands then.
  void play({required void Function() onUnheard});

  /// Has it fall silent.
  void pause();

  /// Ends both. Idempotent.
  Future<void> close();
}

/// A player with an output of its own, known to the platform side of the
/// arbiter: on iOS and macOS.
final class PcmOwnOutlet implements PcmOutlet {
  PcmOwnOutlet._(this.player, this._sound) {
    player.events.listen((event) {
      // One that plays again has asked for an output since.
      if (event != PcmPlayerEvent.noOutput || player.isPlaying) return;
      _onUnheard?.call();
    });
  }

  /// Opens a player of [file] over an [output].
  static Future<PcmOwnOutlet> open(
    NativeSoundFile file, {
    required PcmOutput output,
    required PlayerHostApi host,
  }) async {
    final player = PcmPlayer.open(file, output: output);
    try {
      return PcmOwnOutlet._(
        player,
        await PcmSoundOutput.of(player, host: host),
      );
    } on Object {
      unawaited(player.dispose());
      rethrow;
    }
  }

  @override
  final PcmPlayer player;

  @override
  Stream<PcmPlayerEvent> get events => player.events;

  final PcmSoundOutput _sound;
  void Function()? _onUnheard;

  @override
  int get id => _sound.id;

  @override
  void play({required void Function() onUnheard}) {
    _onUnheard = onUnheard;
    player.play();
  }

  @override
  void pause() => player.pause();

  @override
  Future<void> close() async {
    _onUnheard = null;
    player.pause();
    try {
      await _sound.remove();
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'mpx_player',
          context: ErrorDescription('while closing a PCM player'),
        ),
      );
    }
    // Not before: until then the platform may call it from any thread.
    await player.dispose();
  }
}

/// A player that is a source of the app's one sound device layer: on Windows
/// and Linux. The arbiter says through its hands which device that is open on.
///
/// It is a source only while it is to be heard, so that the layer closes the
/// output of an app that is silent.
final class PcmLayerOutlet implements PcmOutlet {
  /// Opens a player of [file] over [_layer], which stays the app's.
  PcmLayerOutlet(NativeSoundFile file, this._layer)
    : player = PcmPlayer.pulled(file) {
    id = player.openTap();
    player.events.listen(_tell);
  }

  final SoundDeviceLayer _layer;

  @override
  final PcmPlayer player;

  final StreamController<PcmPlayerEvent> _events = StreamController.broadcast();

  @override
  Stream<PcmPlayerEvent> get events => _events.stream;

  // From the last sound handed over until it is heard.
  Timer? _leaving;

  void _tell(PcmPlayerEvent event) {
    if (_events.isClosed) return;
    _events.add(event);
    if (event != PcmPlayerEvent.ended) return;
    _leaving?.cancel();
    _leaving = Timer(
      _layer.outputDelay,
      () => _events.add(PcmPlayerEvent.heard),
    );
  }

  @override
  late final int id;
  SoundSource? _source;

  // Whether the source was told to end.
  bool _isStopping = false;

  // Set while it is to be heard.
  void Function()? _onUnheard;

  @override
  void play({required void Function() onUnheard}) {
    _onUnheard = onUnheard;
    _leaving?.cancel();
    player.play();
    if (_source == null) _attach();
  }

  void _attach() {
    final source = _source = _layer.attach(read: PcmPlayer.reader, user: id);
    unawaited(source.ended.then((_) => _ended()));
  }

  void _ended() {
    _source = null;
    final wasStopped = _isStopping;
    _isStopping = false;
    final onUnheard = _onUnheard;
    if (onUnheard == null) return;
    // Played again while it fell. Not sooner: two sources would share the sound.
    if (wasStopped) return _attach();
    _onUnheard = null;
    player.pause();
    onUnheard();
  }

  @override
  void pause() {
    _onUnheard = null;
    player.pause();
    if (_source case final source?) {
      _isStopping = true;
      source.stop();
    }
  }

  @override
  Future<void> close() async {
    pause();
    _leaving?.cancel();
    unawaited(_events.close());
    await _source?.ended;
    await player.dispose();
  }
}
