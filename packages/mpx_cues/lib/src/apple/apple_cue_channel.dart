import 'package:flutter/services.dart';

/// The channel to the native side of iOS and macOS.
///
/// Nothing on it fails: where there is no native side the answer is null.
///
/// | Method | Arguments | Answer |
/// | --- | --- | --- |
/// | `open` | the bytes of a file | the sample's number, or null |
/// | `close` | the sample's number | null |
/// | `play` | `sample`, `voice`, `volume` | when it is over: whether it began |
/// | `stop` | the voice's number | null |
/// | `haptic` | a list of `touch`, `intensity`, `after` (µs) | null |
/// | `prepareHaptic` | a list of touches | null |
abstract final class AppleCueChannel {
  static const MethodChannel _channel = MethodChannel('dev.mpx.cues');

  /// Calls [method].
  static Future<T?> call<T>(String method, Object? arguments) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
