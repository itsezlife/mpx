/// Every test file of the package, run as one: one compile and one process
/// instead of one per file. A new `*_test.dart` is imported here and its
/// `main` called inside a group of its own; the files share the process, so a
/// test that changes global state restores it.
library;

import 'package:flutter_test/flutter_test.dart';

import 'cache/capture_cache_test.dart' as capture_cache_test;
import 'camera/camera_preview_test.dart' as camera_preview_test;
import 'camera/camera_slot_preview_test.dart' as camera_slot_preview_test;
import 'camera/camera_tilt_test.dart' as camera_tilt_test;
import 'camera/capture_surface_ios_test.dart' as capture_surface_ios_test;
import 'camera/capture_surface_test.dart' as capture_surface_test;
import 'camera/fake_camera_ownership_contract_test.dart'
    as fake_camera_ownership_contract_test;
import 'camera/fake_camera_session_contract_test.dart'
    as fake_camera_session_contract_test;
import 'camera/platform_camera_session_test.dart'
    as platform_camera_session_test;
import 'package_test.dart' as package_test;
import 'pixels/dart_pixel_encoder_contract_test.dart'
    as dart_pixel_encoder_contract_test;
import 'pixels/platform_pixel_encoder_test.dart' as platform_pixel_encoder_test;
import 'prepare/capture_media_preparation_contract_test.dart'
    as capture_media_preparation_contract_test;
import 'prepare/capture_media_preparation_test.dart'
    as capture_media_preparation_test;
import 'prepare/fake_preparation_codec_contract_test.dart'
    as fake_preparation_codec_contract_test;
import 'prepare/media_preparer_test.dart' as media_preparer_test;
import 'prepare/preparation_policy_test.dart' as preparation_policy_test;
import 'preset/compression_preset_test.dart' as compression_preset_test;
import 'record/capture_record_session_preview_test.dart'
    as capture_record_session_preview_test;
import 'record/capture_record_session_round_test.dart'
    as capture_record_session_round_test;
import 'record/capture_record_session_speech_test.dart'
    as capture_record_session_speech_test;
import 'record/capture_record_session_test.dart' as capture_record_session_test;
import 'record/capture_record_session_voice_test.dart'
    as capture_record_session_voice_test;
import 'round/apple_round_facts_test.dart' as apple_round_facts_test;
import 'round/fake_round_video_recorder_contract_test.dart'
    as fake_round_video_recorder_contract_test;
import 'round/platform_round_video_recorder_test.dart'
    as platform_round_video_recorder_test;
import 'round/round_video_preview_test.dart' as round_video_preview_test;
import 'transcode/capture_video_excerpts_test.dart'
    as capture_video_excerpts_test;
import 'transcode/fake_transcoder_contract_test.dart'
    as fake_transcoder_contract_test;
import 'transcode/frame_map_cases_test.dart' as frame_map_cases_test;
import 'transcode/late_picture_test.dart' as late_picture_test;
import 'transcode/platform_transcoder_test.dart' as platform_transcoder_test;
import 'transcode/transcode_plan_encoder_test.dart'
    as transcode_plan_encoder_test;
import 'transcode/transcode_plan_test.dart' as transcode_plan_test;
import 'transcode/transcoder_release_test.dart' as transcoder_release_test;
import 'voice/apple_microphone_test.dart' as apple_microphone_test;
import 'voice/codec_voice_recorder_test.dart' as codec_voice_recorder_test;
import 'voice/fake_pcm_capture_hand_contract_test.dart'
    as fake_pcm_capture_hand_contract_test;
import 'voice/fake_voice_recorder_contract_test.dart'
    as fake_voice_recorder_contract_test;
import 'voice/platform_capture_hand_test.dart' as platform_capture_hand_test;
import 'voice/sound_device_capture_hand_test.dart'
    as sound_device_capture_hand_test;

void main() {
  group('capture_cache_test', capture_cache_test.main);
  group('camera_preview_test', camera_preview_test.main);
  group('camera_slot_preview_test', camera_slot_preview_test.main);
  group('camera_tilt_test', camera_tilt_test.main);
  group('capture_surface_ios_test', capture_surface_ios_test.main);
  group('capture_surface_test', capture_surface_test.main);
  group(
    'fake_camera_ownership_contract_test',
    fake_camera_ownership_contract_test.main,
  );
  group(
    'fake_camera_session_contract_test',
    fake_camera_session_contract_test.main,
  );
  group('platform_camera_session_test', platform_camera_session_test.main);
  group('package_test', package_test.main);
  group(
    'dart_pixel_encoder_contract_test',
    dart_pixel_encoder_contract_test.main,
  );
  group('platform_pixel_encoder_test', platform_pixel_encoder_test.main);
  group('compression_preset_test', compression_preset_test.main);
  group('preparation_policy_test', preparation_policy_test.main);
  group(
    'capture_media_preparation_contract_test',
    capture_media_preparation_contract_test.main,
  );
  group('capture_media_preparation_test', capture_media_preparation_test.main);
  group(
    'fake_preparation_codec_contract_test',
    fake_preparation_codec_contract_test.main,
  );
  group('media_preparer_test', media_preparer_test.main);
  group(
    'capture_record_session_preview_test',
    capture_record_session_preview_test.main,
  );
  group(
    'capture_record_session_round_test',
    capture_record_session_round_test.main,
  );
  group(
    'capture_record_session_speech_test',
    capture_record_session_speech_test.main,
  );
  group('capture_record_session_test', capture_record_session_test.main);
  group(
    'capture_record_session_voice_test',
    capture_record_session_voice_test.main,
  );
  group(
    'fake_round_video_recorder_contract_test',
    fake_round_video_recorder_contract_test.main,
  );
  group(
    'platform_round_video_recorder_test',
    platform_round_video_recorder_test.main,
  );
  group('apple_round_facts_test', apple_round_facts_test.main);
  group('round_video_preview_test', round_video_preview_test.main);
  group('capture_video_excerpts_test', capture_video_excerpts_test.main);
  group('fake_transcoder_contract_test', fake_transcoder_contract_test.main);
  group('frame_map_cases_test', frame_map_cases_test.main);
  group('late_picture_test', late_picture_test.main);
  group('platform_transcoder_test', platform_transcoder_test.main);
  group('transcode_plan_encoder_test', transcode_plan_encoder_test.main);
  group('transcode_plan_test', transcode_plan_test.main);
  group('transcoder_release_test', transcoder_release_test.main);
  group('apple_microphone_test', apple_microphone_test.main);
  group('codec_voice_recorder_test', codec_voice_recorder_test.main);
  group(
    'fake_pcm_capture_hand_contract_test',
    fake_pcm_capture_hand_contract_test.main,
  );
  group(
    'fake_voice_recorder_contract_test',
    fake_voice_recorder_contract_test.main,
  );
  group('platform_capture_hand_test', platform_capture_hand_test.main);
  group('sound_device_capture_hand_test', sound_device_capture_hand_test.main);
}
