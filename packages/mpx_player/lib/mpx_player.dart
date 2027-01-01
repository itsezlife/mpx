/// The hardware player of mpx: a pool of players keyed by `MediaKey`, leased
/// by the surfaces that show them.
///
/// A host creates one `PlayerPool` over the platform's `PlayerBackend`. A
/// surface takes a `PlayerLease` for a key, sends it commands (play, pause,
/// seek, speed, loop, volume), listens to its `PlayerState` and draws it with
/// `PlayerView`. Every lease of a key shares one player, so a hand-off from
/// one surface to another keeps position and buffer. A `PlayerBudget` bounds
/// how many players hold an engine and how many play.
///
/// `PlayerPool.openFrames` reads single frames of a key beside its player
/// (`PlayerFrameReader`): a strip, a cover, the picture at a time.
///
/// A `FeedPolicy` holds the rules of a scrolling surface (the 25 feed knobs
/// with defaults); `FeedListPlanner` turns what a list shows into
/// what plays, what is in view and what preloads. A `FeedController` runs
/// it inside any host scrollable whose cells are `FeedSlot`s.
///
/// A `SharedPlayer` plays an app's voices, round videos and music, in two slots
/// that no view owns, under the app's sound arbiter. A `NowPlayingPublisher`
/// shows what it plays in the system's media controls.
///
/// A `PlatformClipSounds` gives the sound of a clip as samples, through the
/// system's decoder, for whoever writes down what is said in it.
///
/// Single-threaded on the UI isolate; no static state.
library;

export 'src/audio/video_sound.dart';
export 'src/backend/picture_in_picture.dart';
export 'src/backend/player_backend.dart';
export 'src/backend/player_engine_table.dart';
export 'src/budget/player_device.dart';
export 'src/clip/platform_clip_sounds.dart';
export 'src/feed/feed_controller.dart';
export 'src/feed/feed_item.dart';
export 'src/feed/feed_list_plan.dart';
export 'src/feed/feed_lite_mode.dart';
export 'src/feed/feed_pager.dart';
export 'src/feed/feed_policy.dart';
export 'src/feed/feed_signals.dart';
export 'src/feed/feed_slot.dart';
export 'src/frames/player_frame_reader.dart';
export 'src/library/playback_library.dart';
export 'src/library/playback_library_source.dart';
export 'src/now_playing/android/android_now_playing_look.dart';
export 'src/now_playing/android/android_now_playing_surface.dart';
export 'src/now_playing/apple/apple_now_playing_surface.dart';
export 'src/now_playing/linux/linux_now_playing_surface.dart';
export 'src/now_playing/now_playing_command.dart';
export 'src/now_playing/now_playing_details.dart';
export 'src/now_playing/now_playing_policy.dart';
export 'src/now_playing/now_playing_publisher.dart';
export 'src/now_playing/now_playing_state.dart';
export 'src/now_playing/now_playing_surface.dart';
export 'src/now_playing/web/web_now_playing_surface.dart';
export 'src/now_playing/windows/windows_now_playing_surface.dart';
export 'src/player/player_diagnostics.dart';
export 'src/player/player_op.dart';
export 'src/player/player_state.dart';
export 'src/pool/player_pool.dart';
export 'src/record/player_record_preview_engine.dart';
export 'src/shared/playback_cover_resolver.dart';
export 'src/shared/playback_heard.dart';
export 'src/shared/playback_item.dart';
export 'src/shared/playback_level.dart';
export 'src/shared/playback_listened_sink.dart';
export 'src/shared/playback_memory_policy.dart';
export 'src/shared/playback_queue.dart';
export 'src/shared/playback_queue_policy.dart';
export 'src/shared/playback_queue_source.dart';
export 'src/shared/playback_scan.dart';
export 'src/shared/playback_slot_state.dart';
export 'src/shared/playback_source_queue.dart';
export 'src/shared/playback_store.dart';
export 'src/shared/playback_volume.dart';
export 'src/shared/playback_volume_keys.dart';
export 'src/shared/policy_shared_player.dart';
export 'src/shared/shared_player.dart';
export 'src/shared/shared_player_policy.dart';
export 'src/source/player_source.dart';
export 'src/web/web_player_backend.dart';
export 'src/widget/player_view.dart';
