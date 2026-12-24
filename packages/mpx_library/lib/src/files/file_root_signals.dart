import 'package:flutter/foundation.dart';
import 'package:mpx_library/src/files/file_root.dart';

/// The change signals of a file source: one per root, made when first asked
/// for, and one for the list of roots.
final class FileRootSignals {
  final Map<FileRootId, _Signal> _roots = {};
  final _Signal _list = _Signal();
  bool _disposed = false;

  /// The signal of the list of roots.
  Listenable get list => _list;

  /// The signal of [root].
  Listenable of(FileRootId root) => _roots[root] ??= _Signal();

  /// Notifies the listeners of [root].
  void notify(FileRootId root) {
    if (!_disposed) _roots[root]?.notify();
  }

  /// Notifies the listeners of the list of roots.
  void notifyList() {
    if (!_disposed) _list.notify();
  }

  /// Drops every listener. The signals stay valid to listen to, silent: a
  /// widget may let go of one after its source is disposed.
  void dispose() => _disposed = true;
}

final class _Signal with ChangeNotifier {
  void notify() => notifyListeners();
}
