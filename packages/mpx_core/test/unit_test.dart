/// Every test file of the package, run as one: one compile and one process
/// instead of one per file. A new `*_test.dart` is imported here and its
/// `main` called inside a group of its own; the files share the process, so a
/// test that changes global state restores it.
library;

import 'package:flutter_test/flutter_test.dart';

import 'asset/asset_cache_budget_test.dart' as asset_cache_budget_test;
import 'asset/asset_cache_demand_test.dart' as asset_cache_demand_test;
import 'asset/asset_cache_diagnostics_test.dart'
    as asset_cache_diagnostics_test;
import 'asset/asset_cache_failure_test.dart' as asset_cache_failure_test;
import 'asset/asset_cache_playback_test.dart' as asset_cache_playback_test;
import 'asset/asset_cache_scaled_budget_test.dart'
    as asset_cache_scaled_budget_test;
import 'asset/asset_cache_scope_test.dart' as asset_cache_scope_test;
import 'asset/asset_covering_decode_test.dart' as asset_covering_decode_test;
import 'asset/asset_fit_test.dart' as asset_fit_test;
import 'asset/asset_foreground_playback_test.dart'
    as asset_foreground_playback_test;
import 'asset/asset_playback_test.dart' as asset_playback_test;
import 'asset/asset_profile_test.dart' as asset_profile_test;
import 'asset/asset_sibling_stage_test.dart' as asset_sibling_stage_test;
import 'asset/asset_spec_test.dart' as asset_spec_test;
import 'asset/asset_stand_in_test.dart' as asset_stand_in_test;
import 'asset/asset_transfer_test.dart' as asset_transfer_test;
import 'asset/preview_paintable_test.dart' as preview_paintable_test;
import 'asset/svg_path_parser_test.dart' as svg_path_parser_test;
import 'audio/audio_waveform_test.dart' as audio_waveform_test;
import 'audio/fake_ogg_opus_codec_test.dart' as fake_ogg_opus_codec_test;
import 'audio/sample_time_test.dart' as sample_time_test;
import 'benchmark/asset_cache_churn_bench_test.dart'
    as asset_cache_churn_bench_test;
import 'benchmark/asset_cache_ratio_bench_test.dart'
    as asset_cache_ratio_bench_test;
import 'diagnostics/mpx_diagnostics_test.dart' as mpx_diagnostics_test;
import 'diagnostics/recording_diagnostics_test.dart'
    as recording_diagnostics_test;
import 'edit/adjust_part_test.dart' as adjust_part_test;
import 'edit/adjust_support_test.dart' as adjust_support_test;
import 'edit/edit_motion_test.dart' as edit_motion_test;
import 'edit/edit_recipe_codec_test.dart' as edit_recipe_codec_test;
import 'edit/edit_recipe_test.dart' as edit_recipe_test;
import 'edit/enhance_table_test.dart' as enhance_table_test;
import 'edit/entities_part_test.dart' as entities_part_test;
import 'edit/frame_loop_cases_test.dart' as frame_loop_cases_test;
import 'edit/frame_loop_test.dart' as frame_loop_test;
import 'edit/geometry_part_test.dart' as geometry_part_test;
import 'edit/layer_test.dart' as layer_test;
import 'edit/paint_part_test.dart' as paint_part_test;
import 'edit/tone_curve_table_test.dart' as tone_curve_table_test;
import 'edit/tone_program_test.dart' as tone_program_test;
import 'edit/tone_values_test.dart' as tone_values_test;
import 'feed/device_inputs_test.dart' as device_inputs_test;
import 'feed/staged_preload_test.dart' as staged_preload_test;
import 'feed/visible_fraction_test.dart' as visible_fraction_test;
import 'identity/media_descriptor_test.dart' as media_descriptor_test;
import 'identity/media_key_test.dart' as media_key_test;
import 'image/frame_counter_return_test.dart' as frame_counter_return_test;
import 'image/image_codec_decoder_test.dart' as image_codec_decoder_test;
import 'image/image_paintable_test.dart' as image_paintable_test;
import 'keyboard/apple_keyboards_checks_test.dart'
    as apple_keyboards_checks_test;
import 'keyboard/keyboard_languages_test.dart' as keyboard_languages_test;
import 'keyboard/keyboard_report_test.dart' as keyboard_report_test;
import 'keyboard/windows_keyboards_test.dart' as windows_keyboards_test;
import 'pipeline/cancellation_token_test.dart' as cancellation_token_test;
import 'pipeline/decoder_registry_test.dart' as decoder_registry_test;
import 'pipeline/fake_adapters_contract_test.dart'
    as fake_adapters_contract_test;
import 'pipeline/fake_media_resolver_contract_test.dart'
    as fake_media_resolver_contract_test;
import 'pipeline/pipeline_derived_preview_test.dart'
    as pipeline_derived_preview_test;
import 'pipeline/pipeline_download_test.dart' as pipeline_download_test;
import 'pipeline/pipeline_fallback_test.dart' as pipeline_fallback_test;
import 'pipeline/pipeline_flow_test.dart' as pipeline_flow_test;
import 'pipeline/pipeline_offline_test.dart' as pipeline_offline_test;
import 'pipeline/pipeline_orchestration_test.dart'
    as pipeline_orchestration_test;
import 'pipeline/pipeline_preview_test.dart' as pipeline_preview_test;
import 'pipeline/pipeline_release_test.dart' as pipeline_release_test;
import 'pipeline/pipeline_resolver_test.dart' as pipeline_resolver_test;
import 'pixels/fake_animation_encoder_test.dart' as fake_animation_encoder_test;
import 'pixels/fake_pixel_encoder_test.dart' as fake_pixel_encoder_test;
import 'pixels/pixel_image_test.dart' as pixel_image_test;
import 'placeholder/mini_thumbnail_test.dart' as mini_thumbnail_test;
import 'placeholder/radial_progress_test.dart' as radial_progress_test;
import 'placeholder/rect_placeholder_test.dart' as rect_placeholder_test;
import 'placeholder/soft_placeholder_test.dart' as soft_placeholder_test;
import 'playback/playback_activity_test.dart' as playback_activity_test;
import 'playback/playback_clock_test.dart' as playback_clock_test;
import 'playback/playback_lifecycle_source_contract_test.dart'
    as playback_lifecycle_source_contract_test;
import 'playback/playback_tick_source_contract_test.dart'
    as playback_tick_source_contract_test;
import 'pool/fake_frame_renderer_contract_test.dart'
    as fake_frame_renderer_contract_test;
import 'pool/frame_atlas_test.dart' as frame_atlas_test;
import 'pool/frame_atlas_visibility_test.dart' as frame_atlas_visibility_test;
import 'pool/frame_page_images_test.dart' as frame_page_images_test;
import 'pool/frame_pool_test.dart' as frame_pool_test;
import 'pool/frame_slot_allocator_test.dart' as frame_slot_allocator_test;
import 'pool/list_frame_page_memory_test.dart' as list_frame_page_memory_test;
import 'pool/pixel_upload_test.dart' as pixel_upload_test;
import 'preparation/fake_media_preparation_test.dart'
    as fake_media_preparation_test;
import 'preparation/fake_video_excerpts_test.dart' as fake_video_excerpts_test;
import 'preparation/preparation_codec_test.dart' as preparation_codec_test;
import 'preparation/preparation_edits_test.dart' as preparation_edits_test;
import 'preparation/preparation_fixture_test.dart' as preparation_fixture_test;
import 'preparation/video_output_test.dart' as video_output_test;
import 'preset/asset_picture_preset_test.dart' as asset_picture_preset_test;
import 'preset/asset_presets_test.dart' as asset_presets_test;
import 'recording/record_contracts_test.dart' as record_contracts_test;
import 'recording/record_dictation_gesture_test.dart'
    as record_dictation_gesture_test;
import 'recording/record_gesture_policy_test.dart'
    as record_gesture_policy_test;
import 'recording/record_gesture_table_test.dart' as record_gesture_table_test;
import 'recording/record_preview_engine_test.dart'
    as record_preview_engine_test;
import 'recording/record_speech_test.dart' as record_speech_test;
import 'recording/record_trim_rules_test.dart' as record_trim_rules_test;
import 'recording/record_values_test.dart' as record_values_test;
import 'segmentation/fake_subject_segmenter_test.dart'
    as fake_subject_segmenter_test;
import 'sound/android/android_sound_hands_test.dart'
    as android_sound_hands_test;
import 'sound/android/android_sound_setup_test.dart'
    as android_sound_setup_test;
import 'sound/apple/apple_sound_hand_checks_test.dart'
    as apple_sound_hand_checks_test;
import 'sound/apple/apple_sound_hands_test.dart' as apple_sound_hands_test;
import 'sound/apple/apple_sound_setup_test.dart' as apple_sound_setup_test;
import 'sound/device/desktop_sound_hands_test.dart' as desktop_sound_hands_test;
import 'sound/device/device_layer_hook_test.dart' as device_layer_hook_test;
import 'sound/device/plain_sound_files_test.dart' as plain_sound_files_test;
import 'sound/device/sound_device_layer_test.dart' as sound_device_layer_test;
import 'sound/ear/apple_ear_checks_test.dart' as apple_ear_checks_test;
import 'sound/ear/ear_sensors_test.dart' as ear_sensors_test;
import 'sound/ear/policy_raise_detector_test.dart'
    as policy_raise_detector_test;
import 'sound/ear/raise_detector_contract_test.dart'
    as raise_detector_contract_test;
import 'sound/ear/raise_motion_test.dart' as raise_motion_test;
import 'sound/ear/sound_arbiter_ear_test.dart' as sound_arbiter_ear_test;
import 'sound/sound_arbiter_test.dart' as sound_arbiter_test;
import 'sound/sound_arbitration_table_test.dart'
    as sound_arbitration_table_test;
import 'sound/sound_contracts_test.dart' as sound_contracts_test;
import 'sound/sound_holders_listenable_test.dart'
    as sound_holders_listenable_test;
import 'sound/sound_measurement_test.dart' as sound_measurement_test;
import 'sound/sound_policies_test.dart' as sound_policies_test;
import 'sound/web_sound_hands_test.dart' as web_sound_hands_test;
import 'speech/speech_contracts_test.dart' as speech_contracts_test;
import 'speech/speech_values_test.dart' as speech_values_test;
import 'texture/fake_frame_texture_host_contract_test.dart'
    as fake_frame_texture_host_contract_test;
import 'texture/frame_texture_pool_test.dart' as frame_texture_pool_test;
import 'texture/frame_texture_scope_test.dart' as frame_texture_scope_test;
import 'texture/platform/platform_host_contract_test.dart'
    as platform_host_contract_test;
import 'texture/platform/platform_host_test.dart' as platform_host_test;
import 'texture/platform/texture_table_test.dart' as texture_table_test;
import 'texture/texture_frame_region_test.dart' as texture_frame_region_test;
import 'transfer/fake_tracked_transfers_test.dart'
    as fake_tracked_transfers_test;
import 'transfer/tracked_download_test.dart' as tracked_download_test;
import 'video/fake_video_effect_chain_test.dart'
    as fake_video_effect_chain_test;
import 'video/fake_video_frame_reader_test.dart'
    as fake_video_frame_reader_test;
import 'video/fake_video_surface_test.dart' as fake_video_surface_test;
import 'video/late_picture_test.dart' as late_picture_test;
import 'video/video_tone_test.dart' as video_tone_test;
import 'widget/asset_cache_provider_test.dart' as asset_cache_provider_test;
import 'widget/asset_view_round_test.dart' as asset_view_round_test;
import 'widget/asset_view_status_test.dart' as asset_view_status_test;
import 'widget/asset_view_test.dart' as asset_view_test;
import 'widget/media_badge_test.dart' as media_badge_test;
import 'widget/media_loading_style_test.dart' as media_loading_style_test;
import 'widget/media_status_control_test.dart' as media_status_control_test;
import 'widget/media_status_painting_test.dart' as media_status_painting_test;
import 'widget/viewport_visibility_test.dart' as viewport_visibility_test;

void main() {
  group('asset_cache_budget_test', asset_cache_budget_test.main);
  group('asset_cache_demand_test', asset_cache_demand_test.main);
  group('asset_cache_diagnostics_test', asset_cache_diagnostics_test.main);
  group('asset_cache_failure_test', asset_cache_failure_test.main);
  group('asset_cache_playback_test', asset_cache_playback_test.main);
  group('asset_cache_scaled_budget_test', asset_cache_scaled_budget_test.main);
  group('asset_cache_scope_test', asset_cache_scope_test.main);
  group('asset_covering_decode_test', asset_covering_decode_test.main);
  group('asset_fit_test', asset_fit_test.main);
  group('asset_foreground_playback_test', asset_foreground_playback_test.main);
  group('asset_playback_test', asset_playback_test.main);
  group('asset_profile_test', asset_profile_test.main);
  group('asset_sibling_stage_test', asset_sibling_stage_test.main);
  group('asset_spec_test', asset_spec_test.main);
  group('asset_stand_in_test', asset_stand_in_test.main);
  group('asset_transfer_test', asset_transfer_test.main);
  group('preview_paintable_test', preview_paintable_test.main);
  group('svg_path_parser_test', svg_path_parser_test.main);
  group('asset_cache_churn_bench_test', asset_cache_churn_bench_test.main);
  group('asset_cache_ratio_bench_test', asset_cache_ratio_bench_test.main);
  group('asset_view_round_test', asset_view_round_test.main);
  group('asset_view_status_test', asset_view_status_test.main);
  group('mpx_diagnostics_test', mpx_diagnostics_test.main);
  group('recording_diagnostics_test', recording_diagnostics_test.main);
  group('adjust_part_test', adjust_part_test.main);
  group('edit_motion_test', edit_motion_test.main);
  group('frame_loop_cases_test', frame_loop_cases_test.main);
  group('frame_loop_test', frame_loop_test.main);
  group('layer_test', layer_test.main);
  group('edit_recipe_codec_test', edit_recipe_codec_test.main);
  group('edit_recipe_test', edit_recipe_test.main);
  group('entities_part_test', entities_part_test.main);
  group('geometry_part_test', geometry_part_test.main);
  group('paint_part_test', paint_part_test.main);
  group('enhance_table_test', enhance_table_test.main);
  group('tone_curve_table_test', tone_curve_table_test.main);
  group('tone_program_test', tone_program_test.main);
  group('tone_values_test', tone_values_test.main);
  group('device_inputs_test', device_inputs_test.main);
  group('media_badge_test', media_badge_test.main);
  group('media_status_control_test', media_status_control_test.main);
  group('media_status_painting_test', media_status_painting_test.main);
  group('staged_preload_test', staged_preload_test.main);
  group('visible_fraction_test', visible_fraction_test.main);
  group('media_descriptor_test', media_descriptor_test.main);
  group('media_key_test', media_key_test.main);
  group('frame_counter_return_test', frame_counter_return_test.main);
  group('image_codec_decoder_test', image_codec_decoder_test.main);
  group('image_paintable_test', image_paintable_test.main);
  group('apple_keyboards_checks_test', apple_keyboards_checks_test.main);
  group('keyboard_languages_test', keyboard_languages_test.main);
  group('keyboard_report_test', keyboard_report_test.main);
  group('windows_keyboards_test', windows_keyboards_test.main);
  group('cancellation_token_test', cancellation_token_test.main);
  group('decoder_registry_test', decoder_registry_test.main);
  group('fake_adapters_contract_test', fake_adapters_contract_test.main);
  group(
    'fake_media_resolver_contract_test',
    fake_media_resolver_contract_test.main,
  );
  group('pipeline_derived_preview_test', pipeline_derived_preview_test.main);
  group('pipeline_download_test', pipeline_download_test.main);
  group('pipeline_fallback_test', pipeline_fallback_test.main);
  group('pipeline_flow_test', pipeline_flow_test.main);
  group('pipeline_offline_test', pipeline_offline_test.main);
  group('pipeline_orchestration_test', pipeline_orchestration_test.main);
  group('pipeline_preview_test', pipeline_preview_test.main);
  group('pipeline_release_test', pipeline_release_test.main);
  group('pipeline_resolver_test', pipeline_resolver_test.main);
  group('mini_thumbnail_test', mini_thumbnail_test.main);
  group('radial_progress_test', radial_progress_test.main);
  group('rect_placeholder_test', rect_placeholder_test.main);
  group('soft_placeholder_test', soft_placeholder_test.main);
  group('playback_activity_test', playback_activity_test.main);
  group('playback_clock_test', playback_clock_test.main);
  group(
    'playback_lifecycle_source_contract_test',
    playback_lifecycle_source_contract_test.main,
  );
  group(
    'playback_tick_source_contract_test',
    playback_tick_source_contract_test.main,
  );
  group(
    'fake_frame_renderer_contract_test',
    fake_frame_renderer_contract_test.main,
  );
  group('frame_atlas_test', frame_atlas_test.main);
  group('frame_atlas_visibility_test', frame_atlas_visibility_test.main);
  group('frame_page_images_test', frame_page_images_test.main);
  group('frame_pool_test', frame_pool_test.main);
  group('frame_slot_allocator_test', frame_slot_allocator_test.main);
  group('list_frame_page_memory_test', list_frame_page_memory_test.main);
  group('pixel_upload_test', pixel_upload_test.main);
  group('asset_picture_preset_test', asset_picture_preset_test.main);
  group('asset_presets_test', asset_presets_test.main);
  group(
    'fake_frame_texture_host_contract_test',
    fake_frame_texture_host_contract_test.main,
  );
  group('frame_texture_pool_test', frame_texture_pool_test.main);
  group('frame_texture_scope_test', frame_texture_scope_test.main);
  group('platform_host_contract_test', platform_host_contract_test.main);
  group('platform_host_test', platform_host_test.main);
  group('texture_table_test', texture_table_test.main);
  group('texture_frame_region_test', texture_frame_region_test.main);
  group('asset_cache_provider_test', asset_cache_provider_test.main);
  group('asset_view_test', asset_view_test.main);
  group('media_loading_style_test', media_loading_style_test.main);
  group('viewport_visibility_test', viewport_visibility_test.main);
  group('fake_media_preparation_test', fake_media_preparation_test.main);
  group('fake_video_excerpts_test', fake_video_excerpts_test.main);
  group('preparation_codec_test', preparation_codec_test.main);
  group('preparation_fixture_test', preparation_fixture_test.main);
  group('fake_tracked_transfers_test', fake_tracked_transfers_test.main);
  group('tracked_download_test', tracked_download_test.main);
  group('adjust_support_test', adjust_support_test.main);
  group('fake_animation_encoder_test', fake_animation_encoder_test.main);
  group('fake_pixel_encoder_test', fake_pixel_encoder_test.main);
  group('pixel_image_test', pixel_image_test.main);
  group('preparation_edits_test', preparation_edits_test.main);
  group('video_output_test', video_output_test.main);
  group('fake_subject_segmenter_test', fake_subject_segmenter_test.main);
  group('fake_video_effect_chain_test', fake_video_effect_chain_test.main);
  group('fake_video_frame_reader_test', fake_video_frame_reader_test.main);
  group('fake_video_surface_test', fake_video_surface_test.main);
  group('late_picture_test', late_picture_test.main);
  group('video_tone_test', video_tone_test.main);
  group('android_sound_hands_test', android_sound_hands_test.main);
  group('android_sound_setup_test', android_sound_setup_test.main);
  group('apple_sound_hand_checks_test', apple_sound_hand_checks_test.main);
  group('apple_sound_hands_test', apple_sound_hands_test.main);
  group('apple_sound_setup_test', apple_sound_setup_test.main);
  group('desktop_sound_hands_test', desktop_sound_hands_test.main);
  group('device_layer_hook_test', device_layer_hook_test.main);
  group('plain_sound_files_test', plain_sound_files_test.main);
  group('sound_device_layer_test', sound_device_layer_test.main);
  group('apple_ear_checks_test', apple_ear_checks_test.main);
  group('ear_sensors_test', ear_sensors_test.main);
  group('policy_raise_detector_test', policy_raise_detector_test.main);
  group('raise_detector_contract_test', raise_detector_contract_test.main);
  group('raise_motion_test', raise_motion_test.main);
  group('sound_arbiter_ear_test', sound_arbiter_ear_test.main);
  group('sound_arbiter_test', sound_arbiter_test.main);
  group('sound_contracts_test', sound_contracts_test.main);
  group('sound_holders_listenable_test', sound_holders_listenable_test.main);
  group('sound_arbitration_table_test', sound_arbitration_table_test.main);
  group('sound_measurement_test', sound_measurement_test.main);
  group('sound_policies_test', sound_policies_test.main);
  group('web_sound_hands_test', web_sound_hands_test.main);
  group('speech_contracts_test', speech_contracts_test.main);
  group('speech_values_test', speech_values_test.main);
  group('record_contracts_test', record_contracts_test.main);
  group('record_dictation_gesture_test', record_dictation_gesture_test.main);
  group('record_gesture_policy_test', record_gesture_policy_test.main);
  group('record_gesture_table_test', record_gesture_table_test.main);
  group('record_preview_engine_test', record_preview_engine_test.main);
  group('record_speech_test', record_speech_test.main);
  group('record_trim_rules_test', record_trim_rules_test.main);
  group('record_values_test', record_values_test.main);
  group('audio_waveform_test', audio_waveform_test.main);
  group('sample_time_test', sample_time_test.main);
  group('fake_ogg_opus_codec_test', fake_ogg_opus_codec_test.main);
}
