import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/src/sound/apple/apple_sound_setup.dart';
import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';
import 'package:mpx_core/src/sound/sound_output.dart';

/// The [SoundHands] of iOS and macOS.
///
/// On iOS they own the app's one audio session: its category, mode and
/// options, whether it is active, the loudspeaker and the microphone, each set
/// as [AppleSoundSetup] says for the decision. Every call is made on one queue
/// of their own, since turning the session on or off can take a fifth of a
/// second.
///
/// macOS has no session: every decision is given, and an output that goes
/// away is reported. Whoever plays opens the chosen device itself.
///
/// The app has one session, so it has one of these: the ones created last work
/// and any before them hear and give nothing more. The Flutter binding has to
/// be there first.
final class AppleSoundHands implements SoundReflexHands {
  /// Creates the hands. [setupOf] replaces the setup of some or all
  /// decisions; null from it leaves the session as it is set.
  AppleSoundHands({
    AppleSoundSetup? Function(SoundDecision decision) setupOf =
        AppleSoundSetup.of,
    @visibleForTesting
    MethodChannel channel = const MethodChannel('dev.mpx.sound'),
  }) : _setupOf = setupOf,
       _channel = channel {
    _last = this;
    _channel.setMethodCallHandler(_heard);
    unawaited(_call<void>('open'));
  }

  /// The hands of this device, or null when it runs neither iOS nor macOS.
  static AppleSoundHands? open() => switch (defaultTargetPlatform) {
    TargetPlatform.iOS ||
    TargetPlatform.macOS when !kIsWeb => AppleSoundHands(),
    _ => null,
  };

  static int _count = 0;
  static AppleSoundHands? _last;

  final AppleSoundSetup? Function(SoundDecision decision) _setupOf;
  final MethodChannel _channel;
  final int _id = ++_count;
  final StreamController<SoundSignal> _signals = StreamController.broadcast();
  bool _isDisposed = false;

  @override
  Stream<SoundSignal> get signals => _signals.stream;

  @override
  Future<SoundApplied> apply(SoundDecision decision) async {
    if (_isDisposed) return SoundApplied.failed;
    final setup = _setupOf(decision);
    final given = await _call<bool>('apply', {
      'active': decision is SoundDecision$Hold,
      'near': decision is SoundDecision$Hold && decision.watchesNear,
      'category': setup?.category.name,
      'mode': setup?.mode.name,
      'options': [...?setup?.options.map((option) => option.name)],
      'speaker': setup?.prefersSpeaker ?? false,
      'headsetInput': setup?.input is SoundInput$Headset,
      'inputId': switch (setup?.input) {
        SoundInput$Device(:final id) => id,
        _ => null,
      },
    });
    return (given ?? false) && !_isDisposed
        ? SoundApplied.done
        : SoundApplied.failed;
  }

  /// See [SoundReflexHands.arm].
  ///
  /// Outputs are made known natively, with `MpxSoundOutputs.add`. On iOS the
  /// UI isolate runs on the main thread and the system tells of an
  /// interruption there too, so against a busy one this helps only when the
  /// output goes away.
  @override
  Future<void> arm(Map<SoundSystemEvent, Set<int>> pauses) async {
    if (_isDisposed) return;
    await _call<void>('arm', {
      'pauses': {
        for (final MapEntry(key: event, value: outputs) in pauses.entries)
          event.name: [...outputs],
      },
    });
  }

  @override
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    if (identical(_last, this)) {
      _last = null;
      _channel.setMethodCallHandler(null);
    }
    await _call<void>('close');
    await _signals.close();
  }

  Future<T?> _call<T>(String method, [Map<String, Object?>? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, {
        ...?arguments,
        'hand': _id,
      });
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> _heard(MethodCall call) async {
    if (_isDisposed) return;
    if (call.arguments case {'hand': final int hand} when hand != _id) return;
    final signal = switch ((call.method, call.arguments)) {
      (
        'event',
        {
          'event': final String name,
          'began': final bool began,
          'paused': final List<Object?> paused,
        },
      ) =>
        switch (SoundSystemEvent.values.asNameMap()[name]) {
          null => null,
          final event when began => SoundSignal.began(
            event,
            paused: {...paused.cast<int>()},
          ),
          final event => SoundSignal.ended(event),
        },
      ('near', {'on': final bool near}) => SoundSignal.near(near: near),
      ('headset', {'on': final bool connected}) => SoundSignal.headset(
        connected: connected,
      ),
      _ => null,
    };
    if (signal != null) _signals.add(signal);
  }
}
