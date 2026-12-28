import 'dart:async';

import 'package:flutter/services.dart';
import 'package:mpx_cues/src/channel/cue_channel.dart';
import 'package:mpx_cues/src/sample/device_ringer.dart';
import 'package:mpx_cues/src/sample/sample_policy.dart';

/// The ringer of an Android device, and its Do Not Disturb as the quiet mode.
/// It reads both and changes neither; no permission is asked.
///
/// Until the platform's first answer it rings. That answer is there before a
/// sample can be loaded.
final class AndroidDeviceRinger implements DeviceRinger {
  /// Creates the ringer and starts listening.
  AndroidDeviceRinger() {
    _watching.add(this);
    if (_watching.length == 1) CueChannel.listen(_heard);
    unawaited(_watch());
  }

  static final Set<AndroidDeviceRinger> _watching = {};

  RingerMode _mode = RingerMode.normal;
  bool _isQuiet = false;

  @override
  RingerMode get mode => _mode;

  @override
  bool get isQuiet => _isQuiet;

  static Future<void> _watch() async =>
      _tell(await CueChannel.call<Object>('watchRinger'));

  static void _heard(MethodCall call) {
    if (call.method == 'ringer') _tell(call.arguments);
  }

  static void _tell(Object? state) {
    if (state case {'mode': final String mode, 'quiet': final bool isQuiet}) {
      for (final ringer in _watching) {
        ringer
          .._mode = RingerMode.values.asNameMap()[mode] ?? RingerMode.normal
          .._isQuiet = isQuiet;
      }
    }
  }

  @override
  void dispose() {
    if (!_watching.remove(this) || _watching.isNotEmpty) return;
    CueChannel.listen(null);
    unawaited(CueChannel.call<void>('leaveRinger'));
  }
}
