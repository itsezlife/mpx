import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

/// Where a native player reads the excerpts that show a video in the quality
/// the user chose: the files a `PickerEditor.excerpts` makes.
///
/// A host that gives its picker's editor [VideoExcerpts] answers its players'
/// `sourcesOf` for their keys from here:
///
/// ```dart
/// sourcesOf: (key) => ExcerptPlayerSources.handles(key)
///     ? ExcerptPlayerSources.of(key)
///     : otherSourcesOf(key),
/// ```
abstract final class ExcerptPlayerSources {
  static const String _prefix = 'video-excerpt:';

  /// The key of the excerpt in the file at [path].
  static MediaKey keyOf(String path) => MediaKey$External('$_prefix$path');

  /// Whether [key] is an excerpt's.
  static bool handles(MediaKey key) =>
      key is MediaKey$External && key.id.startsWith(_prefix);

  /// The one local source of [key]; none for a key from elsewhere.
  static List<PlayerSource> of(MediaKey key) => switch (key) {
    MediaKey$External(:final id) when id.startsWith(_prefix) => [
      PlayerSource.local(Uri.file(id.substring(_prefix.length))),
    ],
    _ => const [],
  };
}
