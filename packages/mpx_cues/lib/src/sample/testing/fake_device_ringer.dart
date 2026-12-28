import 'package:mpx_cues/src/sample/device_ringer.dart';
import 'package:mpx_cues/src/sample/sample_policy.dart';

/// A [DeviceRinger] the test sets.
final class FakeDeviceRinger implements DeviceRinger {
  @override
  RingerMode mode = RingerMode.normal;

  @override
  bool isQuiet = false;

  /// Whether [dispose] ran.
  bool isDisposed = false;

  @override
  void dispose() => isDisposed = true;
}
