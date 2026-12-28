import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/native/player_messages.g.dart';
import 'package:mpx_player/src/pcm/pcm_player.dart';

/// A [PcmPlayer]'s output as the platform side of the sound arbiter knows it:
/// what pauses it at a system event and releases it before the audio session
/// is turned off.
final class PcmSoundOutput {
  PcmSoundOutput._(this._host, this.id);

  /// Makes [player] known.
  static Future<PcmSoundOutput> of(
    PcmPlayer player, {
    PlayerHostApi? host,
  }) async {
    final api = host ?? PlayerHostApi();
    final id = await api.addSoundOutput(
      PcmPlayer.pauser,
      PcmPlayer.releaser,
      player.address,
    );
    return PcmSoundOutput._(api, id);
  }

  final PlayerHostApi _host;

  /// What its claim carries: [SoundHandle.outputId].
  final int id;

  bool _isRemoved = false;

  /// Has the platform forget the player. Wait for it before the player is
  /// disposed: until then it may still be paused from any thread. Idempotent.
  Future<void> remove() async {
    if (_isRemoved) return;
    _isRemoved = true;
    await _host.removeSoundOutput(id);
  }
}
