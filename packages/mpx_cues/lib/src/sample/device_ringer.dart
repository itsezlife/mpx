import 'package:mpx_cues/src/sample/sample_policy.dart';

/// What the device says of its ringer, for hands whose platform has one.
///
/// Both answers are there at once, kept up to date by the platform side, so a
/// play does not wait for them.
abstract interface class DeviceRinger {
  /// The ringer of a device without one: it rings and is never quiet.
  const factory DeviceRinger.none() = _NoRinger;

  /// What it is set to.
  RingerMode get mode;

  /// Whether the device is in a quiet mode, as far as an app may know.
  bool get isQuiet;

  /// Stops listening. Idempotent.
  void dispose();
}

final class _NoRinger implements DeviceRinger {
  const _NoRinger();

  @override
  RingerMode get mode => RingerMode.normal;

  @override
  bool get isQuiet => false;

  @override
  void dispose() {}
}
