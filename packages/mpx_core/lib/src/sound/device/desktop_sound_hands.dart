import 'dart:async';

import 'package:mpx_core/src/sound/device/sound_device_layer.dart';
import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';
import 'package:mpx_core/src/sound/sound_output.dart';

/// The desktop's [SoundHands]. The system asks nobody who may sound: there is
/// the device the app's one mixed output is open on, the microphone the next
/// recording uses, and the output that is unplugged.
///
/// An unplugged output is [SoundSystemEvent.outputGone]; what sounds goes on
/// in the system's default one by itself, unless the arbiter pauses it. A
/// lost input is told to whoever records ([SoundRecording.blocks] ends).
final class DesktopSoundHands implements SoundHands {
  /// Creates hands over [layer], which they own.
  DesktopSoundHands(this.layer) {
    _lost = layer.events
        .where((event) => event == SoundDeviceEvent.outputLost)
        .listen(
          (_) => _signals.add(
            const SoundSignal.began(SoundSystemEvent.outputGone),
          ),
        );
  }

  /// The hands of this computer, or null where the app has no device layer;
  /// see [SoundDeviceLayer.open].
  static DesktopSoundHands? open() => switch (SoundDeviceLayer.open()) {
    null => null,
    final layer => DesktopSoundHands(layer),
  };

  /// The devices. Everything the app plays and records on the desktop goes
  /// through this one layer.
  final SoundDeviceLayer layer;

  final StreamController<SoundSignal> _signals = StreamController.broadcast();
  late final StreamSubscription<SoundDeviceEvent> _lost;
  bool _isDisposed = false;

  @override
  Stream<SoundSignal> get signals => _signals.stream;

  @override
  Future<SoundApplied> apply(SoundDecision decision) async {
    if (_isDisposed) return SoundApplied.failed;
    switch (decision) {
      case SoundDecision$Rest():
        layer.releaseOutput();
      case SoundDecision$Hold(:final kinds, :final output, :final input):
        if (input != null) {
          layer.chooseInput(switch (input) {
            SoundInput$Device(:final id) => id,
            _ => null,
          });
        }
        if (kinds.every((kind) => kind.usesMicrophone)) {
          layer.releaseOutput();
          break;
        }
        final isOpen = await layer.holdOutput(switch (output) {
          SoundOutput$Device(:final id) => id,
          _ => null,
        });
        if (!isOpen) {
          layer.releaseOutput();
          return SoundApplied.failed;
        }
    }
    return SoundApplied.done;
  }

  @override
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    await _lost.cancel();
    await layer.dispose();
    await _signals.close();
  }
}
