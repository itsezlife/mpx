/// Every test file of the package, run as one: one compile and one process
/// instead of one per file. A new `*_test.dart` is imported here and its
/// `main` called inside a group of its own; the files share the process, so a
/// test that changes global state restores it.
library;

import 'package:flutter_test/flutter_test.dart';

import 'apple/volume_checks_test.dart' as volume_checks_test;
import 'audio/audio_owner_test.dart' as audio_owner_test;
import 'audio/no_platform_sound_test.dart' as no_platform_sound_test;
import 'audio/video_sound_test.dart' as video_sound_test;
import 'backend/fake_player_engine_contract_test.dart'
    as fake_player_engine_contract_test;
import 'backend/player_engine_table_test.dart' as player_engine_table_test;
import 'budget/player_device_test.dart' as player_device_test;
import 'clip/mp4_sound_track_test.dart' as mp4_sound_track_test;
import 'clip/platform_clip_sounds_test.dart' as platform_clip_sounds_test;
import 'feed/feed_controller_test.dart' as feed_controller_test;
import 'feed/feed_list_policy_test.dart' as feed_list_policy_test;
import 'feed/feed_lite_mode_test.dart' as feed_lite_mode_test;
import 'feed/feed_pager_test.dart' as feed_pager_test;
import 'feed/feed_signals_test.dart' as feed_signals_test;
import 'feed/feed_slot_test.dart' as feed_slot_test;
import 'frames/player_frame_reader_test.dart' as player_frame_reader_test;
import 'library/playback_library_source_contract_test.dart'
    as playback_library_source_contract_test;
import 'library/playback_library_test.dart' as playback_library_test;
import 'native/native_frame_reader_test.dart' as native_frame_reader_test;
import 'native/native_player_backend_test.dart' as native_player_backend_test;
import 'native/platform_still_decoder_test.dart' as platform_still_decoder_test;
import 'now_playing/android_now_playing_surface_test.dart'
    as android_now_playing_surface_test;
import 'now_playing/apple_now_playing_surface_test.dart'
    as apple_now_playing_surface_test;
import 'now_playing/linux_now_playing_surface_test.dart'
    as linux_now_playing_surface_test;
import 'now_playing/now_playing_player_test.dart' as now_playing_player_test;
import 'now_playing/now_playing_policy_test.dart' as now_playing_policy_test;
import 'now_playing/now_playing_publisher_test.dart'
    as now_playing_publisher_test;
import 'now_playing/now_playing_surface_contract_test.dart'
    as now_playing_surface_contract_test;
import 'now_playing/settling_test.dart' as settling_test;
import 'now_playing/web_now_playing_surface_test.dart'
    as web_now_playing_surface_test;
import 'now_playing/windows_now_playing_surface_test.dart'
    as windows_now_playing_surface_test;
import 'pcm/fake_native_sound_files_test.dart' as fake_native_sound_files_test;
import 'pcm/pcm_hook_test.dart' as pcm_hook_test;
import 'pcm/pcm_layer_engine_test.dart' as pcm_layer_engine_test;
import 'pcm/pcm_output_test.dart' as pcm_output_test;
import 'pcm/pcm_player_backend_test.dart' as pcm_player_backend_test;
import 'pcm/pcm_player_test.dart' as pcm_player_test;
import 'pcm/pcm_sound_output_test.dart' as pcm_sound_output_test;
import 'pcm/pcm_source_bytes_test.dart' as pcm_source_bytes_test;
import 'pcm/pcm_source_stream_test.dart' as pcm_source_stream_test;
import 'pcm/pcm_streamed_engine_test.dart' as pcm_streamed_engine_test;
import 'pool/effect_chain_test.dart' as effect_chain_test;
import 'pool/handoff_test.dart' as handoff_test;
import 'pool/picture_in_picture_test.dart' as picture_in_picture_test;
import 'pool/player_pool_test.dart' as player_pool_test;
import 'pool/pool_sound_test.dart' as pool_sound_test;
import 'record/player_record_preview_engine_test.dart'
    as player_record_preview_engine_test;
import 'shared/playback_heard_test.dart' as playback_heard_test;
import 'shared/playback_level_test.dart' as playback_level_test;
import 'shared/playback_listened_sink_test.dart' as playback_listened_sink_test;
import 'shared/playback_queue_contract_test.dart'
    as playback_queue_contract_test;
import 'shared/playback_queue_policy_test.dart' as playback_queue_policy_test;
import 'shared/playback_queue_source_contract_test.dart'
    as playback_queue_source_contract_test;
import 'shared/playback_scan_test.dart' as playback_scan_test;
import 'shared/playback_source_queue_test.dart' as playback_source_queue_test;
import 'shared/playback_store_contract_test.dart'
    as playback_store_contract_test;
import 'shared/playback_volume_keys_test.dart' as playback_volume_keys_test;
import 'shared/shared_player_arbiter_test.dart' as shared_player_arbiter_test;
import 'shared/shared_player_contract_test.dart' as shared_player_contract_test;
import 'shared/shared_player_heard_test.dart' as shared_player_heard_test;
import 'shared/shared_player_level_test.dart' as shared_player_level_test;
import 'shared/shared_player_listened_test.dart' as shared_player_listened_test;
import 'shared/shared_player_memory_test.dart' as shared_player_memory_test;
import 'shared/shared_player_policy_test.dart' as shared_player_policy_test;
import 'shared/shared_player_queue_test.dart' as shared_player_queue_test;
import 'shared/shared_player_table_test.dart' as shared_player_table_test;
import 'web/web_player_backend_test.dart' as web_player_backend_test;
import 'web_compile_test.dart' as web_compile_test;
import 'widget/player_view_test.dart' as player_view_test;

void main() {
  group('volume_checks_test', volume_checks_test.main);
  group('audio_owner_test', audio_owner_test.main);
  group('no_platform_sound_test', no_platform_sound_test.main);
  group('video_sound_test', video_sound_test.main);
  group(
    'fake_player_engine_contract_test',
    fake_player_engine_contract_test.main,
  );
  group('player_engine_table_test', player_engine_table_test.main);
  group('player_device_test', player_device_test.main);
  group('mp4_sound_track_test', mp4_sound_track_test.main);
  group('platform_clip_sounds_test', platform_clip_sounds_test.main);
  group('feed_controller_test', feed_controller_test.main);
  group('feed_list_policy_test', feed_list_policy_test.main);
  group('feed_lite_mode_test', feed_lite_mode_test.main);
  group('feed_pager_test', feed_pager_test.main);
  group('feed_signals_test', feed_signals_test.main);
  group('feed_slot_test', feed_slot_test.main);
  group('player_frame_reader_test', player_frame_reader_test.main);
  group(
    'playback_library_source_contract_test',
    playback_library_source_contract_test.main,
  );
  group('playback_library_test', playback_library_test.main);
  group('native_frame_reader_test', native_frame_reader_test.main);
  group('native_player_backend_test', native_player_backend_test.main);
  group('platform_still_decoder_test', platform_still_decoder_test.main);
  group(
    'android_now_playing_surface_test',
    android_now_playing_surface_test.main,
  );
  group('apple_now_playing_surface_test', apple_now_playing_surface_test.main);
  group('linux_now_playing_surface_test', linux_now_playing_surface_test.main);
  group('now_playing_player_test', now_playing_player_test.main);
  group('now_playing_policy_test', now_playing_policy_test.main);
  group('now_playing_publisher_test', now_playing_publisher_test.main);
  group(
    'now_playing_surface_contract_test',
    now_playing_surface_contract_test.main,
  );
  group('settling_test', settling_test.main);
  group('web_now_playing_surface_test', web_now_playing_surface_test.main);
  group(
    'windows_now_playing_surface_test',
    windows_now_playing_surface_test.main,
  );
  group('fake_native_sound_files_test', fake_native_sound_files_test.main);
  group('pcm_hook_test', pcm_hook_test.main);
  group('pcm_layer_engine_test', pcm_layer_engine_test.main);
  group('pcm_output_test', pcm_output_test.main);
  group('pcm_player_backend_test', pcm_player_backend_test.main);
  group('pcm_player_test', pcm_player_test.main);
  group('pcm_sound_output_test', pcm_sound_output_test.main);
  group('pcm_source_bytes_test', pcm_source_bytes_test.main);
  group('pcm_source_stream_test', pcm_source_stream_test.main);
  group('pcm_streamed_engine_test', pcm_streamed_engine_test.main);
  group('effect_chain_test', effect_chain_test.main);
  group('handoff_test', handoff_test.main);
  group('picture_in_picture_test', picture_in_picture_test.main);
  group('player_pool_test', player_pool_test.main);
  group('pool_sound_test', pool_sound_test.main);
  group(
    'player_record_preview_engine_test',
    player_record_preview_engine_test.main,
  );
  group('playback_heard_test', playback_heard_test.main);
  group('shared_player_heard_test', shared_player_heard_test.main);
  group('playback_listened_sink_test', playback_listened_sink_test.main);
  group('shared_player_memory_test', shared_player_memory_test.main);
  group('playback_store_contract_test', playback_store_contract_test.main);
  group('playback_scan_test', playback_scan_test.main);
  group('shared_player_queue_test', shared_player_queue_test.main);
  group('shared_player_level_test', shared_player_level_test.main);
  group('shared_player_listened_test', shared_player_listened_test.main);
  group('playback_queue_contract_test', playback_queue_contract_test.main);
  group('playback_queue_policy_test', playback_queue_policy_test.main);
  group(
    'playback_queue_source_contract_test',
    playback_queue_source_contract_test.main,
  );
  group('playback_source_queue_test', playback_source_queue_test.main);
  group('playback_level_test', playback_level_test.main);
  group('playback_volume_keys_test', playback_volume_keys_test.main);
  group('shared_player_arbiter_test', shared_player_arbiter_test.main);
  group('shared_player_contract_test', shared_player_contract_test.main);
  group('shared_player_policy_test', shared_player_policy_test.main);
  group('shared_player_table_test', shared_player_table_test.main);
  group('web_player_backend_test', web_player_backend_test.main);
  group('web_compile_test', web_compile_test.main);
  group('player_view_test', player_view_test.main);
}
