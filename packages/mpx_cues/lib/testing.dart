/// Fakes and contract suites for the seams of `mpx_cues`.
///
/// Opt-in: production entry points never export these, and production code
/// never imports them.
library;

export 'src/haptic/testing/fake_haptic_player.dart';
export 'src/haptic/testing/haptic_player_contract.dart';
export 'src/sample/testing/fake_device_ringer.dart';
export 'src/sample/testing/fake_sample_hands.dart';
export 'src/sample/testing/fake_sample_output.dart';
export 'src/sample/testing/fake_sample_player.dart';
export 'src/sample/testing/sample_hands_contract.dart';
export 'src/sample/testing/sample_output_contract.dart';
export 'src/sample/testing/sample_player_contract.dart';
