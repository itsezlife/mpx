/// Short feedback for mpx: samples and haptics.
///
/// A `SamplePlayer` plays short sounds from an asset or a file. Each play is a
/// passing claim with the app's `SoundArbiter`, so what sounds or records
/// goes on as the arbiter's table says. `PolicySamplePlayer` follows a
/// `SamplePolicy` and works through `SampleHands`, the platform side;
/// `PlatformSampleHands` gives this platform's. A
/// `HapticPlayer` plays the closed set of `HapticKind`s and files no claim; a
/// `HapticPolicy` says when it is still.
///
/// Neither takes a switch: a host that has "Sounds" or "Haptics" in its
/// settings gates its own calls.
library;

export 'src/android/android_device_ringer.dart';
export 'src/android/android_haptic_figure.dart';
export 'src/android/android_haptic_player.dart';
export 'src/android/android_sample_setup.dart';
export 'src/apple/apple_haptic_player.dart';
export 'src/diagnostics/cue_op.dart';
export 'src/haptic/haptic_kind.dart';
export 'src/haptic/haptic_pattern.dart';
export 'src/haptic/haptic_player.dart';
export 'src/haptic/haptic_policy.dart';
export 'src/haptic/platform_haptic_player.dart';
export 'src/haptic/policy_haptic_player.dart';
export 'src/haptic/web/web_haptic_player.dart';
export 'src/sample/decoded/decoded_sample_hands.dart';
export 'src/sample/decoded/sample_output.dart';
export 'src/sample/device_ringer.dart';
export 'src/sample/platform_sample_hands.dart';
export 'src/sample/policy_sample_player.dart';
export 'src/sample/sample_hands.dart';
export 'src/sample/sample_player.dart';
export 'src/sample/sample_policy.dart';
export 'src/sample/sample_source.dart';
