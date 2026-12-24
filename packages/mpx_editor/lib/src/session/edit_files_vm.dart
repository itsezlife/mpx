import 'dart:io';
import 'dart:typed_data';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/session/edit_files.dart';

/// The hook behind [EditFiles.directory] where there are files.
EditFiles $createEditFiles(String path) => EditFiles$VM(path);

/// [EditFiles] in the directory at [path].
final class EditFiles$VM implements EditFiles {
  /// Creates the files.
  const EditFiles$VM(this.path);

  /// The directory; it need not exist.
  final String path;

  @override
  String pathOf(RecipeAssetId name) => '$path/${name.value}';

  @override
  EditSource sourceOf(RecipeAssetId name) => EditSource.file(pathOf(name));

  @override
  Future<void> prepare() => Directory(path).create(recursive: true);

  @override
  Future<Set<RecipeAssetId>> list() async {
    final directory = Directory(path);
    if (!directory.existsSync()) return {};
    return {
      await for (final entry in directory.list(followLinks: false))
        if (entry is File)
          if (entry.uri.pathSegments.last case final name
              when RecipeAssetId.isValid(name))
            RecipeAssetId(name),
    };
  }

  @override
  Future<void> write(RecipeAssetId name, Uint8List bytes) async {
    await prepare();
    await File(pathOf(name)).writeAsBytes(bytes, flush: true);
  }

  @override
  Future<void> delete(Set<RecipeAssetId> names) async {
    for (final name in names) {
      try {
        await File(pathOf(name)).delete();
      } on PathNotFoundException {
        // Gone is what was asked for.
      }
    }
  }
}
