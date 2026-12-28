/// Fakes and contract suites for the seams of `mpx_player`.
///
/// Opt-in: production entry points never export these, and production code
/// never imports them.
library;

export 'src/testing/fake_native_sound_files.dart';
export 'src/testing/fake_now_playing_surface.dart';
export 'src/testing/fake_platform_still_backend.dart';
export 'src/testing/fake_playback_cover_resolver.dart';
export 'src/testing/fake_playback_heard_sink.dart';
export 'src/testing/fake_playback_library_source.dart';
export 'src/testing/fake_playback_listened_sink.dart';
export 'src/testing/fake_playback_queue.dart';
export 'src/testing/fake_playback_queue_source.dart';
export 'src/testing/fake_playback_store.dart';
export 'src/testing/fake_playback_volume_keys.dart';
export 'src/testing/fake_player_backend.dart';
export 'src/testing/fake_shared_player.dart';
export 'src/testing/now_playing_surface_contract.dart';
export 'src/testing/picture_in_picture_contract.dart';
export 'src/testing/playback_cover_resolver_contract.dart';
export 'src/testing/playback_heard_sink_contract.dart';
export 'src/testing/playback_library_source_contract.dart';
export 'src/testing/playback_listened_sink_contract.dart';
export 'src/testing/playback_queue_contract.dart';
export 'src/testing/playback_queue_source_contract.dart';
export 'src/testing/playback_store_contract.dart';
export 'src/testing/playback_volume_keys_contract.dart';
export 'src/testing/player_engine_contract.dart';
export 'src/testing/shared_player_contract.dart';
