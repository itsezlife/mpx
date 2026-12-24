import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/session/edit_files_vm.dart'
    if (dart.library.js_interop) 'package:mpx_editor/src/session/edit_files_js.dart';

/// Where results and the files of recipes are kept: a place of the host's
/// that holds nothing else.
///
/// A session writes here when it finishes, never before. From then on the
/// files are the host's: it deletes those of a result it lets go of, and at
/// start those no stored result names ([EditFilesSweep.sweep]).
///
/// `EditFilesContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class EditFiles {
  /// The files in the directory at [path], made when it is first written to.
  /// Not in a browser, which has none: throws an [UnsupportedError] there.
  factory EditFiles.directory(String path) => $createEditFiles(path);

  /// Files in memory, gone with this object: for a browser, whose host stores
  /// the bytes itself.
  factory EditFiles.memory() = _MemoryEditFiles;

  /// The path an encoder can write [name] at, once [prepare] was called; null
  /// where there are no paths.
  String? pathOf(RecipeAssetId name);

  /// The picture in the file [name]; reading it fails when there is no such
  /// file.
  EditSource sourceOf(RecipeAssetId name);

  /// Makes the place ready to be written to.
  Future<void> prepare();

  /// The files there are. A place that was never written to has none.
  Future<Set<RecipeAssetId>> list();

  /// Writes [bytes] as [name], in place of what was there.
  Future<void> write(RecipeAssetId name, Uint8List bytes);

  /// Deletes the files called [names]; one that is not there is no error.
  Future<void> delete(Set<RecipeAssetId> names);
}

/// The cleaning a host does at start.
extension EditFilesSweep on EditFiles {
  /// Deletes every file but [keep], the files of all results the host still
  /// stores, and returns what went. Not while a session finishes: its new
  /// files are in no stored result yet.
  Future<Set<RecipeAssetId>> sweep({required Set<RecipeAssetId> keep}) async {
    final gone = (await list()).difference(keep);
    await delete(gone);
    return gone;
  }
}

final class _MemoryEditFiles implements EditFiles {
  final Map<RecipeAssetId, Uint8List> _files = {};

  @override
  String? pathOf(RecipeAssetId name) => null;

  // No bytes are no picture, so reading a file that is not there fails.
  @override
  EditSource sourceOf(RecipeAssetId name) =>
      EditSource.bytes(_files[name] ?? Uint8List(0));

  @override
  Future<void> prepare() async {}

  @override
  Future<Set<RecipeAssetId>> list() async => {..._files.keys};

  @override
  Future<void> write(RecipeAssetId name, Uint8List bytes) async =>
      _files[name] = bytes;

  @override
  Future<void> delete(Set<RecipeAssetId> names) async =>
      names.forEach(_files.remove);
}
