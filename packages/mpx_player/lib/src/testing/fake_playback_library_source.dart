import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/library/playback_library_source.dart';

/// A [PlaybackLibrarySource] over folders a test changes.
final class FakePlaybackLibrarySource extends ChangeNotifier
    implements PlaybackLibrarySource {
  /// Creates a source of [tree]: the folders in each folder, by its path joined
  /// with "/", those at the top by "".
  FakePlaybackLibrarySource(this._tree);

  Map<String, List<PlaybackFolder>> _tree;

  /// Every path asked for, oldest first.
  final List<String> asked = [];

  /// What the next question fails with; used up by it.
  Exception? failNext;

  /// Whether someone hears the changes.
  bool get isHeard => hasListeners;

  /// The folders. Setting them notifies.
  Map<String, List<PlaybackFolder>> get tree => _tree;

  set tree(Map<String, List<PlaybackFolder>> value) {
    _tree = value;
    notifyListeners();
  }

  @override
  Future<List<PlaybackFolder>> folders(List<String> path) async {
    asked.add(path.join('/'));
    final error = failNext;
    failNext = null;
    if (error != null) throw error;
    return _tree[path.join('/')] ?? const [];
  }
}
