import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/session/session.dart';

/// [EditFiles] in a map a test can look into.
final class FakeEditFiles implements EditFiles {
  /// Creates the files, holding [files] from the start.
  FakeEditFiles([Map<RecipeAssetId, Uint8List> files = const {}])
    : files = {...files};

  /// What is kept, by name.
  final Map<RecipeAssetId, Uint8List> files;

  /// Every name written, in order.
  final List<RecipeAssetId> writes = [];

  /// Fails every write with this, while it is set.
  Exception? failure;

  /// Whether writes wait, each for its own completer in [held].
  bool hold = false;

  /// The writes that began while [hold] was set, in order: complete one to let
  /// it go on.
  final List<Completer<void>> held = [];

  /// Where [pathOf] says the files are, for what is only told of them; none
  /// is there.
  String? directory;

  @override
  String? pathOf(RecipeAssetId name) => switch (directory) {
    final directory? => '$directory/${name.value}',
    null => null,
  };

  @override
  EditSource sourceOf(RecipeAssetId name) =>
      EditSource.bytes(files[name] ?? Uint8List(0));

  @override
  Future<void> prepare() async {}

  @override
  Future<Set<RecipeAssetId>> list() async => {...files.keys};

  @override
  Future<void> write(RecipeAssetId name, Uint8List bytes) async {
    if (hold) {
      final gate = Completer<void>();
      held.add(gate);
      await gate.future;
    }
    if (failure case final failure?) throw failure;
    writes.add(name);
    files[name] = bytes;
  }

  @override
  Future<void> delete(Set<RecipeAssetId> names) async =>
      names.forEach(files.remove);
}
