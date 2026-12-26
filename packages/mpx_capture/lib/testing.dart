/// Fakes and contract suites for the seams of `mpx_capture`.
///
/// Opt-in: production entry points never export these, and production code
/// never imports them.
library;

export 'src/testing/camera_ownership_contract.dart';
export 'src/testing/camera_session_contract.dart';
export 'src/testing/fake_camera.dart';
export 'src/testing/fake_camera_session.dart';
export 'src/testing/fake_pcm_capture_hand.dart';
export 'src/testing/fake_preparation_codec.dart';
export 'src/testing/fake_round_preview_pictures.dart';
export 'src/testing/fake_round_video_recorder.dart';
export 'src/testing/fake_transcoder.dart';
export 'src/testing/fake_voice_recorder.dart';
export 'src/testing/pcm_capture_hand_contract.dart';
export 'src/testing/preparation_codec_contract.dart';
export 'src/testing/round_preview_pictures_contract.dart';
export 'src/testing/round_video_recorder_contract.dart';
export 'src/testing/transcoder_contract.dart';
export 'src/testing/voice_recorder_contract.dart';
