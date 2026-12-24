import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

/// The media keys of edited pictures: `MediaKey.external('edited-media:<file>')`
/// names a file of an [EditFiles].
///
/// Every finished edit writes a file of a new name, so a key never stands for
/// two pictures and no cache has to forget one.
abstract final class EditedKeys {
  static const String _prefix = 'edited-media:';

  /// The key of the picture in [file].
  static MediaKey keyOf(RecipeAssetId file) =>
      MediaKey$External('$_prefix${file.value}');

  /// The file [key] names, or null when it is not such a key.
  static RecipeAssetId? read(MediaKey key) {
    if (key is! MediaKey$External || !key.id.startsWith(_prefix)) return null;
    final name = key.id.substring(_prefix.length);
    return RecipeAssetId.isValid(name) ? RecipeAssetId(name) : null;
  }
}

/// The [ContentFetcher] of edited pictures ([EditedKeys]) in a place of
/// [EditFiles].
///
/// A host that gives its picker an editor composes it beside its other
/// fetchers, routing the keys [handles] accepts here; any other key fails as
/// permanent, and so does a file that is gone.
final class EditedFetcher implements ContentFetcher {
  /// Creates the fetcher over [files].
  const EditedFetcher(this.files);

  /// Where the pictures are.
  final EditFiles files;

  /// Whether [key] is an edited picture's.
  static bool handles(MediaKey key) => EditedKeys.read(key) != null;

  @override
  Future<FetchedContent> fetch(FetchRequest request) async {
    final file = EditedKeys.read(request.descriptor.key);
    if (file == null) {
      throw FetchFailure.permanent(
        'not an edited picture: ${request.descriptor.key}',
      );
    }
    return switch (files.sourceOf(file)) {
      EditSource$File(:final path) => FetchedContent.file(path),
      EditSource$Bytes(:final bytes) when bytes.isNotEmpty =>
        FetchedContent.bytes(bytes),
      _ => throw FetchFailure.permanent('no file ${file.value}'),
    };
  }

  @override
  bool needsDownload(MediaKey key) => false;
}
