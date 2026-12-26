/// Fakes and contract suites for the seams of `mpx_core`.
///
/// Opt-in: production entry points never export these, and production code
/// never imports them.
library;

export 'src/asset/testing/asset_playback_contract.dart';
export 'src/asset/testing/fake_asset_paintable.dart';
export 'src/asset/testing/fake_asset_producer.dart';
export 'src/asset/testing/manual_memory_pressure.dart';
export 'src/diagnostics/testing/mpx_diagnostics_contract.dart';
export 'src/diagnostics/testing/recording_diagnostics.dart';
export 'src/edit/testing/enhance_reference.dart';
export 'src/edit/testing/frame_loop_samples.dart';
export 'src/edit/testing/picture_reference.dart';
export 'src/edit/testing/tone_reference.dart';
export 'src/pipeline/testing/asset_fetcher_contract.dart';
export 'src/pipeline/testing/decoder_contract.dart';
export 'src/pipeline/testing/fake_auto_download_policy.dart';
export 'src/pipeline/testing/fake_decoder.dart';
export 'src/pipeline/testing/fake_fetcher.dart';
export 'src/pipeline/testing/fake_media_resolver.dart';
export 'src/pipeline/testing/fake_preview_store.dart';
export 'src/pipeline/testing/manual_clock.dart';
export 'src/pipeline/testing/media_resolver_contract.dart';
export 'src/pixels/testing/animation_encoder_contract.dart';
export 'src/pixels/testing/fake_animation_encoder.dart';
export 'src/pixels/testing/fake_pixel_encoder.dart';
export 'src/pixels/testing/pixel_encoder_contract.dart';
export 'src/playback/testing/manual_playback_lifecycle_source.dart';
export 'src/playback/testing/manual_playback_tick_source.dart';
export 'src/playback/testing/manual_timers.dart';
export 'src/playback/testing/playback_lifecycle_source_contract.dart';
export 'src/playback/testing/playback_tick_source_contract.dart';
export 'src/pool/testing/fake_frame_renderer.dart';
export 'src/pool/testing/frame_renderer_contract.dart';
export 'src/preparation/testing/fake_media_preparation.dart';
export 'src/preparation/testing/fake_video_excerpts.dart';
export 'src/preparation/testing/media_preparation_contract.dart';
export 'src/preparation/testing/video_excerpts_contract.dart';
export 'src/segmentation/testing/fake_subject_segmenter.dart';
export 'src/segmentation/testing/subject_segmenter_contract.dart';
export 'src/sound/testing/fake_sound_arbiter.dart';
export 'src/sound/testing/fake_sound_hands.dart';
export 'src/sound/testing/sound_arbiter_contract.dart';
export 'src/sound/testing/sound_hands_contract.dart';
export 'src/texture/testing/fake_frame_texture_host.dart';
export 'src/texture/testing/fake_texture_frame_writer.dart';
export 'src/texture/testing/frame_texture_host_contract.dart';
export 'src/transfer/testing/fake_tracked_transfers.dart';
export 'src/transfer/testing/tracked_transfers_contract.dart';
export 'src/video/testing/fake_video_effect_chain.dart';
export 'src/video/testing/fake_video_frame_reader.dart';
export 'src/video/testing/fake_video_surface.dart';
export 'src/video/testing/video_effect_chain_contract.dart';
export 'src/video/testing/video_frame_reader_contract.dart';
export 'src/video/testing/video_surface_contract.dart';
export 'src/video/testing/video_tone_parity.dart';
