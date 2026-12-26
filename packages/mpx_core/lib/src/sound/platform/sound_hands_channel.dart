import 'dart:async';

import 'package:flutter/services.dart';
import 'package:mpx_core/src/diagnostics/mpx_diagnostics.dart';
import 'package:mpx_core/src/diagnostics/mpx_event.dart';
import 'package:mpx_core/src/diagnostics/sound_op.dart';
import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';

/// The way to the native side of a phone's hands, the same on every platform
/// that has one: what they apply differs, the rest does not.
///
/// The app has one sound, so the one created last works; any before it hears
/// and gives nothing more.
final class SoundHandsChannel {
  /// Opens the native side over [_channel].
  SoundHandsChannel(this._channel) {
    _last = this;
    _channel.setMethodCallHandler(_heard);
    unawaited(_call<void>('open'));
  }

  /// The channel both platforms answer on.
  static const MethodChannel platform = MethodChannel('dev.mpx.sound');

  /// How long an answer may take. Far longer than any platform needs: a call
  /// that hangs must not keep the app from ever sounding again.
  static const Duration _patience = Duration(seconds: 10);

  static int _count = 0;
  static SoundHandsChannel? _last;

  final MethodChannel _channel;
  final int _id = ++_count;
  final StreamController<SoundSignal> _signals = StreamController.broadcast();
  bool _isDisposed = false;

  /// See [SoundHands.signals].
  Stream<SoundSignal> get signals => _signals.stream;

  /// Has the native side apply [setup].
  Future<SoundApplied> apply(
    SoundDecision decision,
    Map<String, Object?> setup,
  ) async {
    if (_isDisposed) return SoundApplied.failed;
    final given = await _call<bool>('apply', {
      'active': decision is SoundDecision$Hold,
      'near': decision is SoundDecision$Hold && decision.watchesNear,
      ...setup,
    });
    return (given ?? false) && !_isDisposed
        ? SoundApplied.done
        : SoundApplied.failed;
  }

  /// See [SoundReflexHands.arm].
  Future<void> arm(Map<SoundSystemEvent, Set<int>> pauses) async {
    if (_isDisposed) return;
    await _call<void>('arm', {
      'pauses': {
        for (final MapEntry(key: event, value: outputs) in pauses.entries)
          event.name: [...outputs],
      },
    });
  }

  /// See [SoundHands.dispose].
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
      return await _channel
          .invokeMethod<T>(method, {...?arguments, 'hand': _id})
          .timeout(_patience);
    } on TimeoutException catch (error, stackTrace) {
      // Whatever it still does is done before the next one, which it queues.
      _report(SoundOp.handSilent, method, error, stackTrace);
    } on MissingPluginException catch (error, stackTrace) {
      _report(SoundOp.handFailed, method, error, stackTrace);
    } on PlatformException catch (error, stackTrace) {
      _report(SoundOp.handFailed, method, error, stackTrace);
    }
    return null;
  }

  static void _report(
    SoundOp op,
    String step,
    Object error,
    StackTrace stackTrace,
  ) => MpxDiagnostics.current.emit(
    MpxEventLevel.warning,
    op,
    fields: () => {'step': step},
    error: error,
    stackTrace: stackTrace,
  );

  Future<void> _heard(MethodCall call) async {
    if (_isDisposed) return;
    if (call.arguments case {'hand': final int hand} when hand != _id) return;
    if ((call.method, call.arguments) case (
      'failed',
      {'step': final String step, 'error': final String error},
    )) {
      // The stack is the native side's; Dart's own says nothing here.
      final stack = (call.arguments as Map<Object?, Object?>)['stack'];
      _report(
        SoundOp.handFailed,
        step,
        PlatformException(code: step, message: error),
        stack is String ? StackTrace.fromString(stack) : StackTrace.empty,
      );
      return;
    }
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
