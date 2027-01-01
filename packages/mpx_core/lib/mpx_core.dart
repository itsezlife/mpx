/// The core of mpx: media identity, the asset cache and its fetch and decode
/// pipeline, the playback clock, budgets and the platform texture hosts.
///
/// A host creates one `AssetCacheScope` and hands it to the surfaces that
/// draw media. A surface calls `attach(key, spec, profile)` with a `MediaKey`
/// and gets an `AssetBinding`: a staged readiness (`none`, `preview`,
/// `placeholder`, `firstFrame`, `full`, never a failed one), an `AssetPaintable` to draw,
/// and a pin that keeps the entry in a byte-budgeted LRU until `detach`.
/// Media is made behind the `AssetProducer` seam: `AssetPipeline` resolves
/// unknown keys through the host's `MediaResolver`, fetches through its
/// `ContentFetcher` and decodes with the `Decoder` registered for the
/// `MediaKind` (`ImageCodecDecoder` reads the engine's image formats). One
/// `PlaybackClock` advances every animation, gated per binding and by
/// host-set pause layers.
///
/// Surfaces draw through `AssetView`, with the scope handed down by
/// `AssetCacheProvider`. `AssetPresets` builds the size, spec and profile of
/// a surface; a host names its own surfaces' presets.
///
/// Playing assets may render into platform textures:
/// `PlatformFrameTextureHost.forPlatform` answers the host of Android, iOS or
/// macOS (null elsewhere), which a `FrameTexturePool` lends to the scope.
///
/// An edit of a picture or a video is an `EditRecipe`: a value of six parts
/// over the untouched original, with its stored form, `EditRecipeCodec`.
///
/// What an editor needs from a platform comes through seams with the native
/// side in other packages: `PixelEncoder` (rendered pixels to a file),
/// `VideoSurface` with its `VideoFrameReader` and `VideoEffectChain` (a video
/// as an editor sees it), `SubjectSegmenter` (the subjects of a still) and
/// `MediaPreparation`, whose input carries the edits of a video.
///
/// Whatever sounds or records files a `SoundClaim` with the app's one
/// `SoundArbiter` and does what the `SoundVerdict` says. `PolicySoundArbiter`
/// follows a `SoundPolicy` (who interrupts whom, how long the sound is held,
/// where it is heard) and works through `SoundHands`, the platform side
/// (`PlatformSoundHands.forPlatform`).
///
/// A record control draws a `RecordSession`: it calls the intents and paints
/// the `RecordPhase`. The recorder behind it is another package's.
/// Sound is written and read through `OggOpusCodec`, a seam an optional package
/// fills; `AudioWaveform` is the row of peaks drawn for it.
///
/// Every package of mpx reports what it does as structured events
/// (`MpxEvent`, an operation from the reporting package's own
/// `DiagnosticOp` enum) through one process-wide policy,
/// `MpxDiagnostics.current`, which the host sets once at start; silent until
/// then. `MpxTrace` adds `Timeline` sections behind the `mpx.trace` define.
///
/// Single-threaded on the UI isolate; no static state beyond that policy.
library;

export 'src/asset/asset_binding.dart';
export 'src/asset/asset_cache_budgets.dart';
export 'src/asset/asset_cache_scope.dart';
export 'src/asset/asset_cache_usage.dart';
export 'src/asset/asset_fit.dart';
export 'src/asset/asset_paintable.dart';
export 'src/asset/asset_playback.dart';
export 'src/asset/asset_preload.dart';
export 'src/asset/asset_preset.dart';
export 'src/asset/asset_producer.dart';
export 'src/asset/asset_profile.dart';
export 'src/asset/asset_readiness.dart';
export 'src/asset/asset_spec.dart';
export 'src/asset/asset_texture.dart';
export 'src/asset/asset_texture_layer.dart';
export 'src/asset/asset_transfer.dart';
export 'src/asset/atlas_sprite.dart';
export 'src/asset/circle_placeholder.dart';
export 'src/asset/clear_placeholder.dart';
export 'src/asset/mini_thumbnail.dart';
export 'src/asset/outline_paintable.dart';
export 'src/asset/radial_progress.dart';
export 'src/asset/rect_placeholder.dart';
export 'src/asset/soft_placeholder.dart';
export 'src/asset/svg_path_data.dart';
export 'src/audio/audio_waveform.dart';
export 'src/audio/native_sound_file.dart';
export 'src/audio/ogg_opus_codec.dart';
export 'src/audio/sample_time.dart';
export 'src/diagnostics/asset_cache_op.dart';
export 'src/diagnostics/binding_op.dart';
export 'src/diagnostics/keyboard_op.dart';
export 'src/diagnostics/mpx_diagnostics.dart';
export 'src/diagnostics/mpx_event.dart';
export 'src/diagnostics/mpx_trace.dart';
export 'src/diagnostics/sound_op.dart';
export 'src/edit/adjust_part.dart';
export 'src/edit/adjust_support.dart';
export 'src/edit/cutout_part.dart';
export 'src/edit/edit_color.dart';
export 'src/edit/edit_motion.dart';
export 'src/edit/edit_recipe.dart';
export 'src/edit/edit_recipe_codec.dart';
export 'src/edit/enhance_table.dart';
export 'src/edit/entities_part.dart';
export 'src/edit/export_settings.dart';
export 'src/edit/frame_loop.dart';
export 'src/edit/geometry_part.dart';
export 'src/edit/output_spec.dart';
export 'src/edit/paint_part.dart';
export 'src/edit/recipe_keys.dart';
export 'src/edit/restored_recipe.dart';
export 'src/edit/source_space.dart';
export 'src/edit/stroke_path.dart';
export 'src/edit/tone_curve_table.dart';
export 'src/edit/tone_values.dart';
export 'src/edit/video_part.dart';
export 'src/identity/media_descriptor.dart';
export 'src/identity/media_key.dart';
export 'src/image/image_codec_decoder.dart';
export 'src/image/image_paintable.dart' show StillImagePaintable;
export 'src/keyboard/keyboard_languages.dart';
export 'src/keyboard/platform_keyboard_languages.dart';
export 'src/pipeline/asset_pipeline.dart';
export 'src/pipeline/auto_download.dart';
export 'src/pipeline/cancellation_token.dart';
export 'src/pipeline/content_fetcher.dart';
export 'src/pipeline/decoder.dart';
export 'src/pipeline/media_resolver.dart';
export 'src/pipeline/preview_store.dart';
export 'src/pixels/animation_encoder.dart';
export 'src/pixels/pixel_encoder.dart';
export 'src/pixels/pixel_image.dart';
export 'src/playback/playback_activity.dart';
export 'src/playback/playback_clock.dart'
    show PlaybackClock, PlaybackSubscription;
export 'src/playback/playback_lifecycle_source.dart';
export 'src/playback/playback_policy.dart';
export 'src/playback/playback_tick_source.dart';
export 'src/playback/scheduler_playback_tick_source.dart';
export 'src/playback/widgets_playback_lifecycle_source.dart';
export 'src/preparation/compression_plan.dart';
export 'src/preparation/compression_preset.dart';
export 'src/preparation/media_preparation.dart';
export 'src/preparation/preparation_codec.dart';
export 'src/preparation/preparation_edits.dart';
export 'src/preparation/preparation_input.dart';
export 'src/preparation/prepared_media.dart';
export 'src/preparation/source_video.dart';
export 'src/preparation/video_excerpts.dart';
export 'src/preparation/video_output.dart';
export 'src/recording/growing_output.dart';
export 'src/recording/record_camera.dart';
export 'src/recording/record_gesture_event.dart';
export 'src/recording/record_gesture_policies.dart';
export 'src/recording/record_gesture_policy.dart';
export 'src/recording/record_gesture_rules.dart';
export 'src/recording/record_intent.dart';
export 'src/recording/record_phase.dart';
export 'src/recording/record_picture.dart';
export 'src/recording/record_playback.dart';
export 'src/recording/record_preview_engine.dart';
export 'src/recording/record_recogniser.dart';
export 'src/recording/record_seams.dart';
export 'src/recording/record_session.dart';
export 'src/recording/record_skin_policies.dart';
export 'src/recording/record_skin_policy.dart';
export 'src/recording/record_speech.dart';
export 'src/recording/record_speech_policy.dart';
export 'src/recording/record_trim_rules.dart';
export 'src/recording/recorded_take.dart';
export 'src/segmentation/segmented_still.dart';
export 'src/segmentation/subject_segmenter.dart';
export 'src/sound/android/android_sound_hands.dart';
export 'src/sound/android/android_sound_setup.dart';
export 'src/sound/apple/apple_sound_hands.dart';
export 'src/sound/apple/apple_sound_setup.dart';
export 'src/sound/device/desktop_sound_hands.dart';
export 'src/sound/device/plain_sound_files.dart';
export 'src/sound/device/sound_device_layer.dart';
export 'src/sound/ear/ear_sensors.dart';
export 'src/sound/ear/platform_ear_sensors.dart';
export 'src/sound/ear/policy_raise_detector.dart';
export 'src/sound/ear/raise_detector.dart';
export 'src/sound/ear/raise_motion.dart';
export 'src/sound/ear/raise_policy.dart';
export 'src/sound/platform/platform_sound_hands.dart';
export 'src/sound/policy_sound_arbiter.dart';
export 'src/sound/sound_arbiter.dart';
export 'src/sound/sound_arbitration_policy.dart';
export 'src/sound/sound_cell.dart';
export 'src/sound/sound_claim.dart';
export 'src/sound/sound_hands.dart';
export 'src/sound/sound_holders_listenable.dart';
export 'src/sound/sound_holding_policy.dart';
export 'src/sound/sound_inputs.dart';
export 'src/sound/sound_kind.dart';
export 'src/sound/sound_output.dart';
export 'src/sound/sound_policies.dart';
export 'src/sound/sound_policy.dart';
export 'src/sound/sound_route_policy.dart';
export 'src/sound/sound_verdict.dart';
export 'src/sound/web/sound_tabs.dart';
export 'src/sound/web/web_sound_hands.dart';
export 'src/speech/clip_file.dart';
export 'src/speech/clip_recogniser.dart';
export 'src/speech/clip_sounds.dart';
export 'src/speech/live_speech.dart';
export 'src/speech/speech_download.dart';
export 'src/speech/speech_failure.dart';
export 'src/speech/speech_models.dart';
export 'src/speech/spoken_language.dart';
export 'src/speech/spoken_text.dart';
export 'src/texture/frame_texture_host.dart';
export 'src/texture/frame_texture_pool.dart';
export 'src/texture/platform/frame_texture_natives.dart';
export 'src/texture/platform/platform_frame_texture_host.dart';
export 'src/texture/texture_frame_writer.dart';
export 'src/transfer/content_file_lease.dart';
export 'src/transfer/tracked_transfers.dart';
export 'src/video/video_effect_chain.dart';
export 'src/video/video_frame_reader.dart';
export 'src/video/video_surface.dart';
export 'src/video/video_tone.dart';
export 'src/widget/asset_cache_provider.dart';
export 'src/widget/asset_load_state.dart';
export 'src/widget/asset_status_overlay.dart';
export 'src/widget/asset_view.dart';
export 'src/widget/media_badge.dart';
export 'src/widget/media_badge_style.dart';
export 'src/widget/media_loading_style.dart';
export 'src/widget/media_status.dart';
export 'src/widget/media_status_control.dart';
export 'src/widget/media_status_mode.dart';
export 'src/widget/media_status_painting.dart';
export 'src/widget/media_status_style.dart';
export 'src/widget/viewport_visibility.dart';
