import 'package:flutter/services.dart';

/// The channel to the native side of iOS, macOS and Android.
///
/// Nothing on it fails: where there is no native side the answer is null.
///
/// | Method | iOS, macOS | Android | Answer |
/// | --- | --- | --- | --- |
/// | `open` | the bytes of a file | `file`, `pooledAs`, `preparedAs`, `streams`, `largestPooled` | the sample's number, or null |
/// | `close` | the sample's number | the same | null |
/// | `play` | `sample`, `voice`, `volume` | these and `usage` | when it is over: whether it began |
/// | `stop` | the voice's number | the same | null |
/// | `haptic` | a list of `touch`, `intensity`, `after` (µs) | `highest`, `primitives`, `predefined`, `timings`, `amplitudes`, `pulse` (ms) | null |
/// | `hapticPattern` | none | `timings` (ms), `amplitudes` (0 still, -1 usual) | null |
/// | `prepareHaptic` | a list of touches | none | null |
/// | `watchRinger`, `leaveRinger` | none | none | `mode`, `quiet`, or null |
///
/// While the ringer is watched Android calls `ringer` with `mode` and `quiet`
/// at each change.
abstract final class CueChannel {
  static const MethodChannel _channel = MethodChannel('dev.mpx.cues');

  /// Calls [method].
  static Future<T?> call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Has [heard] told of the platform's own calls; null for nobody.
  static void listen(void Function(MethodCall call)? heard) => _channel
      .setMethodCallHandler(heard == null ? null : (call) async => heard(call));
}
