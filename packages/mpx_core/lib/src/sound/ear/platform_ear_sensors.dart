import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/src/diagnostics/mpx_diagnostics.dart';
import 'package:mpx_core/src/diagnostics/mpx_event.dart';
import 'package:mpx_core/src/diagnostics/sound_op.dart';
import 'package:mpx_core/src/sound/ear/ear_sensors.dart';
import 'package:mpx_core/src/sound/ear/policy_raise_detector.dart';
import 'package:mpx_core/src/sound/ear/raise_detector.dart';
import 'package:mpx_core/src/sound/ear/raise_policy.dart';

/// The [EarSensors] of a phone: Android's sensor service, or iOS's proximity
/// monitoring and motion manager.
///
/// No permission is asked for them. On Android the screen goes dark only in an
/// app that declares `android.permission.WAKE_LOCK`, else it stays on and
/// `SoundOp.handFailed` says so; iOS darkens it by itself while the distance is
/// read.
///
/// The app has one phone, so the ones created last work and any before them
/// read nothing more. The Flutter binding has to be there first.
final class PlatformEarSensors implements EarSensors {
  /// Opens the sensors.
  PlatformEarSensors({@visibleForTesting MethodChannel channel = platform})
    : _channel = channel {
    _last = this;
    _channel.setMethodCallHandler(_heard);
    abilities = _open();
  }

  /// The channel both platforms answer on.
  static const MethodChannel platform = MethodChannel('dev.mpx.ear');

  /// A detector over the sensors of this phone that follows [policy], its
  /// platform's preset when left out; null where there is no ear. Call it once
  /// per app and give it to the arbiter, which owns it.
  static RaiseDetector? detector({RaisePolicy? policy}) {
    final preset = switch (defaultTargetPlatform) {
      TargetPlatform.android when !kIsWeb => RaisePolicy.android,
      TargetPlatform.iOS when !kIsWeb => RaisePolicy.ios,
      _ => null,
    };
    if (preset == null) return null;
    return PolicyRaiseDetector(
      sensors: PlatformEarSensors(),
      policy: policy ?? preset,
    );
  }

  static int _count = 0;
  static PlatformEarSensors? _last;

  final MethodChannel _channel;
  final int _id = ++_count;
  final StreamController<EarSample> _samples = StreamController.broadcast();
  EarSense _sensed = EarSense.nothing;
  bool _isDisposed = false;

  @override
  late final Future<EarAbilities> abilities;

  @override
  Stream<EarSample> get samples => _samples.stream;

  Future<EarAbilities> _open() async =>
      switch (await _call<Map<Object?, Object?>>('open')) {
        {'near': final bool near, 'motion': final bool motion} => EarAbilities(
          near: near,
          motion: motion,
        ),
        _ => EarAbilities.none,
      };

  @override
  void sense(EarSense sense) {
    if (_isDisposed || sense == _sensed) return;
    _sensed = sense;
    unawaited(
      _call<void>('sense', {
        'near': sense.near,
        'motionEvery': sense.motionEvery?.inMicroseconds,
        'turnsScreenOff': sense.turnsScreenOff,
      }),
    );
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
    await _samples.close();
  }

  Future<T?> _call<T>(String method, [Map<String, Object?>? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, {
        ...?arguments,
        'ear': _id,
      });
    } on MissingPluginException catch (error, stackTrace) {
      _report(method, error, stackTrace);
    } on PlatformException catch (error, stackTrace) {
      _report(method, error, stackTrace);
    }
    return null;
  }

  static void _report(String method, Object error, StackTrace stackTrace) =>
      MpxDiagnostics.current.emit(
        MpxEventLevel.warning,
        SoundOp.handFailed,
        fields: () => {'step': 'ear.$method'},
        error: error,
        stackTrace: stackTrace,
      );

  Future<void> _heard(MethodCall call) async {
    if (_isDisposed) return;
    final sample = switch (call.arguments) {
      {
        'ear': final int ear,
        'kind': final String kind,
        'at': final int at,
        'values': final Float64List values,
      }
          when call.method == 'read' && ear == _id =>
        _sampleOf(kind, Duration(microseconds: at), values),
      _ => null,
    };
    // One read before it was no longer asked for comes late.
    final isAsked = sample is EarSample$Distance
        ? _sensed.near
        : _sensed.motionEvery != null;
    if (sample != null && isAsked) _samples.add(sample);
  }

  static EarSample? _sampleOf(String kind, Duration at, Float64List values) =>
      switch ((kind, values)) {
        ('distance', [final distance, final maximum]) => EarSample.distance(
          at,
          distance,
          maximum: maximum,
        ),
        ('gravity', [final x, final y, final z]) => EarSample.gravity(
          at,
          x,
          y,
          z,
        ),
        ('movement', [final x, final y, final z]) => EarSample.movement(
          at,
          x,
          y,
          z,
        ),
        ('acceleration', [final x, final y, final z]) => EarSample.acceleration(
          at,
          x,
          y,
          z,
        ),
        _ => null,
      };
}
