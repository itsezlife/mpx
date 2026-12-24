import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_library/src/files/directory_levels.dart';
import 'package:mpx_library/src/files/file_entry.dart';
import 'package:mpx_library/src/files/file_root.dart';
import 'package:mpx_library/src/files/file_root_signals.dart';
import 'package:mpx_library/src/files/file_sort.dart';
import 'package:mpx_library/src/files/file_source.dart';
import 'package:mpx_library/src/files/files_op.dart';
import 'package:mpx_library/src/platform/android_storage_wire.dart';

/// The [FileSource] of Android's storage: a root for the device's shared
/// storage and one per mounted removable volume, walked or opened by the
/// system picker as [AndroidStorage.reach] decides.
///
/// The plugin tells the volumes and the rights; the levels are listed with
/// `dart:io`. The storage is read again when a volume is mounted or removed,
/// and when the app resumes, since the user grants all-files access and
/// takes permissions back in the system settings.
final class AndroidFileSource implements FileSource {
  /// Creates the source over the plugin's channels.
  AndroidFileSource({
    required MethodChannel methods,
    required EventChannel events,
    bool watchLifecycle = true,
  }) : _methods = methods {
    _subscription = events.receiveBroadcastStream().listen(
      (_) => unawaited(refresh()),
      // No events from this platform side: the roots are still read at
      // every resume and every [roots].
      onError: (Object error, StackTrace _) =>
          FilesOp.reportRootsFailure(_codeOf(error)),
    );
    if (watchLifecycle) {
      _lifecycle = AppLifecycleListener(onResume: () => unawaited(refresh()));
    }
  }

  final MethodChannel _methods;
  final FileRootSignals _signals = FileRootSignals();
  // Cancelled in [dispose].
  // ignore: cancel_subscriptions
  StreamSubscription<Object?>? _subscription;
  AppLifecycleListener? _lifecycle;

  // Null until the first read, which is no change.
  Map<FileRootId, _StorageRoot>? _roots;
  Future<void>? _reading;
  int _lastRead = 0;
  bool _disposed = false;

  @override
  Listenable get rootsChanged => _signals.list;

  @override
  Listenable changesOf(FileRootId root) => _signals.of(root);

  @override
  Future<List<FileRoot>> roots() async {
    await refresh();
    return FilesOp.reportRoots(
      List.unmodifiable([
        for (final held in _roots?.values ?? const <_StorageRoot>[]) held.root,
      ]),
    );
  }

  @override
  FileRootAccess accessOf(FileRootId root) =>
      _roots?[root]?.access ?? FileRootAccess.gone;

  @override
  Future<FileRootAccess> requestAccess(FileRootId root) async {
    if (accessOf(root) != FileRootAccess.needsGrant) return accessOf(root);
    try {
      await _methods.invokeMethod<void>('requestAccess');
    } on PlatformException catch (error) {
      FilesOp.reportRootsFailure(error.code);
    }
    await refresh();
    return FilesOp.reportRequest(root, accessOf(root));
  }

  @override
  Future<FileLevelPage> page(
    FileRootId root,
    FolderPath path, {
    required int offset,
    required int limit,
    FileSort sort = FileSort.name,
  }) async {
    if (_roots == null) await refresh();
    final held = _roots?[root];
    if (held == null || held.access != FileRootAccess.available) {
      throw FilesOp.reportFailure(FileRootUnavailable(root, accessOf(root)));
    }
    if (held.root.reach != const FileReach.walked()) {
      throw UnsupportedError('${root.value} is not walked');
    }
    try {
      return await held.levels.page(
        path,
        offset: offset,
        limit: limit,
        sort: sort,
      );
    } on FileRootUnavailable {
      // Pulled out, and the system's word of it is still on the way.
      await refresh();
      rethrow;
    }
  }

  /// Reads the storage again and notifies what changed.
  Future<void> refresh() => _reading = _read(++_lastRead);

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _lifecycle?.dispose();
    _signals.dispose();
    await _subscription?.cancel();
  }

  Future<void> _read(int read) async {
    final storage = await _storage();
    // A later read has begun: its answer is newer, and whoever waits for
    // this one waits for that.
    if (read != _lastRead) return _reading;
    if (_disposed) return;

    final before = _roots;
    final after = <FileRootId, _StorageRoot>{};
    for (final volume in _ordered(storage?.volumes ?? const [])) {
      final id = volume.rootId;
      if (id == null || storage == null) continue;
      final root = _StorageRoot(
        root: FileRoot(
          id: id,
          kind: volume.primary
              ? FileRootKind.deviceStorage
              : FileRootKind.removableStorage,
          reach: storage.reach,
          name: volume.primary ? null : volume.label,
        ),
        access: storage.access,
        levels: DirectoryLevels(id, volume.path),
      );
      final held = before?[id];
      // The same root keeps its levels, so paging goes on across a resume.
      after[id] = held != null && held.isSameAs(root) ? held : root;
    }
    _roots = after;
    if (before == null) return;

    final changed = [
      for (final id in {...before.keys, ...after.keys})
        if (!identical(before[id], after[id])) id,
    ];
    if (changed.isEmpty) return;
    for (final id in changed) {
      FilesOp.reportChange(id, accessOf(id));
      _signals.notify(id);
    }
    final offered = [for (final held in after.values) held.root];
    if (!listEquals(offered, [for (final held in before.values) held.root])) {
      _signals.notifyList();
    }
  }

  Future<AndroidStorage?> _storage() async {
    try {
      final map = await _methods.invokeMethod<Map<Object?, Object?>>('storage');
      if (map != null) return const AndroidStorageCodec().decode(map);
      FilesOp.reportRootsFailure('noAnswer');
    } on Exception catch (error) {
      FilesOp.reportRootsFailure(_codeOf(error));
    }
    return null;
  }

  // The message can hold a path: the code alone is reported.
  static String _codeOf(Object error) => switch (error) {
    PlatformException(:final code) => code,
    MissingPluginException() => 'noPlugin',
    FormatException() => 'badAnswer',
    _ => 'failed',
  };

  static List<AndroidVolume> _ordered(List<AndroidVolume> volumes) => [
    ...volumes.where((volume) => volume.primary).take(1),
    ...volumes.where((volume) => !volume.primary),
  ];
}

final class _StorageRoot {
  const _StorageRoot({
    required this.root,
    required this.access,
    required this.levels,
  });

  final FileRoot root;
  final FileRootAccess access;
  final DirectoryLevels levels;

  bool isSameAs(_StorageRoot other) =>
      root == other.root &&
      access == other.access &&
      levels.directory == other.levels.directory;
}
