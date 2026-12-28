import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/library/playback_library_source.dart';
import 'package:mpx_player/src/now_playing/now_playing_details.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_queue_policy.dart';
import 'package:mpx_player/src/shared/playback_queue_source.dart';

/// One line of a [PlaybackLibrary]: a folder, or an item that plays.
@immutable
final class PlaybackLibraryEntry {
  /// Creates an entry.
  const PlaybackLibraryEntry({
    required this.id,
    required this.title,
    this.subtitle,
    this.cover,
    this.duration,
    this.isFolder = false,
  });

  /// Its name in the whole library.
  final String id;

  /// Its first line.
  final String title;

  /// Its second line.
  final String? subtitle;

  /// Its picture.
  final NowPlayingCover? cover;

  /// How long an item is, where that is known.
  final Duration? duration;

  /// Whether it is opened; an item is played.
  final bool isFolder;

  @override
  String toString() => 'PlaybackLibraryEntry($id, $title)';
}

/// What the app plays, to be found and started outside it: the entries of a
/// host's [PlaybackLibrarySource] by name and by page.
///
/// A surface that can show it takes it (`AndroidNowPlayingSurface`).
final class PlaybackLibrary {
  /// Creates the library of [source].
  ///
  /// [detailsOf] says what an item is called, as a `NowPlayingPublisher` asks
  /// it. [onPlay] plays an item with the source of its folder as its queue:
  ///
  /// ```dart
  /// onPlay: (item, from) => player.play(item, queue: PlaybackSourceQueue(from)),
  /// ```
  PlaybackLibrary({
    required this.source,
    required NowPlayingLookup detailsOf,
    required void Function(PlaybackItem item, PlaybackQueueSource from) onPlay,
  }) : _detailsOf = detailsOf,
       _onPlay = onPlay {
    source.addListener(_forget);
  }

  /// The host's folders.
  final PlaybackLibrarySource source;

  final NowPlayingLookup _detailsOf;
  final void Function(PlaybackItem item, PlaybackQueueSource from) _onPlay;
  final Map<String, _PageEnds> _ends = {};
  final Map<String, _Given> _given = {};
  int _changes = 0;

  // What was given may be what is not to be shown any more.
  void _forget() {
    _changes++;
    _given.clear();
    _ends.clear();
  }

  /// Listens to the source no more.
  void dispose() {
    source.removeListener(_forget);
    _forget();
  }

  /// The entries in [folder], or at the top for null: the page numbered [page]
  /// from 0 of [size] each. Empty past the last one and for a folder that is not
  /// there. An error of the source's is passed on.
  Future<List<PlaybackLibraryEntry>> entries(
    String? folder, {
    int page = 0,
    int size = 50,
  }) async {
    final asked = _changes;
    final found = await _find(folder, page, size);
    // It may not be shown any more.
    if (asked != _changes) return const [];
    return [for (final (entry, played) in found) _give(entry, played)];
  }

  Future<List<_Given>> _find(String? folder, int page, int size) async {
    final path = folder == null ? const <String>[] : _pathOf(folder);
    if (path == null) return const [];
    if (path.isNotEmpty) {
      final beside = await source.folders(path.sublist(0, path.length - 1));
      final opened = beside.where((folder) => folder.id == path.last);
      if (opened.isEmpty) return const [];
      if (opened.first case PlaybackFolder(source: final items?)) {
        final found = await _pageOf(opened.first, folder!, page, size);
        return [
          for (final item in found) (_entryOf(item, path), (item, items)),
        ];
      }
    }
    final folders = await source.folders(path);
    return [
      for (final folder in folders.skip(page * size).take(size))
        (
          PlaybackLibraryEntry(
            id: _nameOf([...path, folder.id]),
            title: folder.title,
            subtitle: folder.subtitle,
            cover: folder.cover,
            isFolder: true,
          ),
          null,
        ),
    ];
  }

  PlaybackLibraryEntry _give(PlaybackLibraryEntry entry, _Played? played) {
    _given[entry.id] = (entry, played);
    return entry;
  }

  /// The page numbered [page] of the items of [folder], in the order they are
  /// listed. A source gives what comes after an item: the pages before are gone
  /// through where they were not given yet.
  Future<List<PlaybackItem>> _pageOf(
    PlaybackFolder folder,
    String name,
    int page,
    int size,
  ) async {
    var ends = _ends[name];
    if (ends == null || page == 0 || ends.size != size) {
      ends = _ends[name] = _PageEnds(size);
    }
    for (var at = ends.last.length; at < page; at++) {
      if (await _read(folder, ends, at) case final passed
          when passed.length < size) {
        return const [];
      }
    }
    return _read(folder, ends, page);
  }

  Future<List<PlaybackItem>> _read(
    PlaybackFolder folder,
    _PageEnds ends,
    int page,
  ) async {
    final found = <PlaybackItem>[];
    var from = page == 0 ? null : ends.last[page - 1];
    var isEnd = false;
    while (!isEnd && found.length < ends.size) {
      final part = await folder.source!.page(
        PlaybackPageRequest(
          from: from,
          towards: folder.first.opposite,
          limit: ends.size - found.length,
        ),
      );
      found.addAll(
        folder.first == PlaybackEnd.newest ? part.items.reversed : part.items,
      );
      isEnd = part.isEnd || part.items.isEmpty;
      from = found.lastOrNull?.key;
    }
    if (found.length == ends.size && ends.last.length == page) {
      ends.last.add(found.last.key);
    }
    return found;
  }

  PlaybackLibraryEntry _entryOf(PlaybackItem item, List<String> path) {
    final details = _detailsOf(item).value;
    return PlaybackLibraryEntry(
      id: _nameOf(path, item),
      title: details.title,
      subtitle: details.performer,
      cover: details.cover,
      duration: item.duration,
    );
  }

  // A folder is named by its path, so that a name can be opened again after the
  // app was closed; an item by its folder, its owner and its id.
  static String _nameOf(List<String> path, [PlaybackItem? item]) => [
    if (item == null) 'folder' else 'item',
    if (item case PlaybackItem(:final key)) ...[key.owner, key.id],
    ...path,
  ].map(Uri.encodeComponent).join('/');

  static List<String>? _pathOf(String name) => switch (name.split('/')) {
    ['folder', ...final path] => path.map(Uri.decodeComponent).toList(),
    _ => null,
  };

  /// The entry named [id]; null when it was not among those given since the
  /// source last changed.
  PlaybackLibraryEntry? entryOf(String id) => _given[id]?.$1;

  /// Plays the item named [id] and says whether there was one; see [entryOf].
  bool play(String id) {
    if (_given[id] case (_, (final item, final from))) {
      _onPlay(item, from);
      return true;
    }
    return false;
  }
}

/// What an item plays from.
typedef _Played = (PlaybackItem, PlaybackQueueSource);
typedef _Given = (PlaybackLibraryEntry, _Played?);

/// Where the pages of a folder given so far end.
final class _PageEnds {
  _PageEnds(this.size);

  final int size;

  /// The last item of each full page, from the first page on.
  final List<PlaybackItemKey> last = [];
}
