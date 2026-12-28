/// Optional media capture for mpx: compression before send against a shared
/// preset table, media preparation by a per-platform policy, a live camera
/// session with a minimal capture surface, round video and voice recording, and
/// capture output kept in the bytes cache under a local media key.
library;

export 'src/cache/capture_cache.dart';
export 'src/camera/camera_preview.dart';
export 'src/camera/camera_session.dart';
export 'src/camera/camera_slot_preview.dart';
export 'src/camera/capture_strip_gallery.dart';
export 'src/camera/capture_surface.dart';
export 'src/camera/capture_surface_policy.dart';
export 'src/camera/platform_camera_sessions.dart';
export 'src/diagnostics/preparation_op.dart';
export 'src/diagnostics/record_op.dart';
export 'src/job/capture_job.dart';
export 'src/pixels/platform_pixel_encoder.dart';
export 'src/prepare/capture_media_preparation.dart';
export 'src/prepare/media_preparer.dart';
export 'src/prepare/platform_preparation_codec.dart';
export 'src/prepare/preparation_codec.dart';
export 'src/prepare/preparation_policy.dart';
export 'src/prepare/web_preparation_codec_stub.dart'
    if (dart.library.js_interop) 'src/prepare/web_preparation_codec.dart';
export 'src/preset/compression_preset.dart';
export 'src/record/capture_record_session.dart';
export 'src/record/record_at_longest.dart';
export 'src/record/record_preview_player.dart' show RecordPreviewPlayer;
export 'src/record/record_preview_policy.dart';
export 'src/record/record_session_policy.dart';
export 'src/round/platform_round_video_recorder.dart';
export 'src/round/round_camera_memory.dart' show RoundCameraMemory;
export 'src/round/round_record_policy.dart';
export 'src/round/round_take_recorder.dart';
export 'src/round/round_video_preview.dart';
export 'src/round/round_video_recorder.dart';
export 'src/round/round_zoom_rules.dart';
export 'src/speech/dictation_recorder.dart' hide DictationSource;
export 'src/transcode/capture_video_excerpts.dart';
export 'src/transcode/platform_transcoder.dart';
export 'src/transcode/transcode_plan.dart';
export 'src/transcode/transcoder.dart';
export 'src/voice/codec_voice_recorder.dart';
export 'src/voice/pcm_capture_hand.dart';
export 'src/voice/pcm_processor.dart';
export 'src/voice/platform_capture_hand.dart';
export 'src/voice/sound_device_capture_hand.dart';
export 'src/voice/voice_record_policy.dart';
export 'src/voice/voice_recorder.dart';
export 'src/voice/web_capture_hand.dart';
