import 'package:flutter/foundation.dart';
import 'package:mpx_library/mpx_library.dart';

/// The albums of a [library] and the one shown, for a grid and an album
/// switcher that stand apart (the switcher in the title of a host's own
/// header).
///
/// It owns both answers: a `LibraryPicker` it is handed to shows [selected]
/// and asks for [reload] when the library may have changed, a switcher
/// calls [choose], and neither knows of the other. The host makes one per
/// library and disposes it.
///
/// It reads nothing by itself, so making one asks the user for nothing.
/// Its listeners are told when an answer changed.
final class LibraryAlbumChoice extends ChangeNotifier {
  /// Creates the choice among the albums of [library].
  LibraryAlbumChoice(this.library) {
    library.access.addListener(_tell);
  }

  /// The library the albums are of.
  final MediaLibrary library;

  List<LibraryAlbum>? _albums;
  LibraryAlbum? _selected;
  // What the listeners were told last.
  List<LibraryAlbum>? _toldAlbums;
  LibraryAlbum? _toldSelected;
  int _reading = 0;
  bool _disposed = false;

  /// The albums, in the library's order; null before they are read and
  /// while the library may not be.
  List<LibraryAlbum>? get albums =>
      library.access.value.canRead ? _albums : null;

  /// The album shown; null exactly when [albums] is, or is empty.
  LibraryAlbum? get selected => library.access.value.canRead ? _selected : null;

  /// Shows [album]; nothing for one that is not among [albums].
  void choose(LibraryAlbum album) {
    for (final offered in albums ?? const <LibraryAlbum>[]) {
      if (offered.id == album.id) {
        _selected = offered;
        _tell();
        return;
      }
    }
  }

  /// Reads the albums again. The album shown stays while the library still
  /// has it, else the first one takes its place. Of readings that overlap
  /// the last one counts.
  Future<void> reload() async {
    final reading = ++_reading;
    final read = await library.albums();
    if (_disposed || reading != _reading) return;
    final shown = _selected?.id;
    _albums = List.unmodifiable(read);
    _selected =
        read.where((album) => album.id == shown).firstOrNull ??
        read.firstOrNull;
    _tell();
  }

  /// Forgets the albums and the one shown, as before the first [reload].
  void reset() {
    _reading++;
    _albums = null;
    _selected = null;
    _tell();
  }

  void _tell() {
    if (listEquals(albums, _toldAlbums) && selected == _toldSelected) return;
    _toldAlbums = albums;
    _toldSelected = selected;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    library.access.removeListener(_tell);
    super.dispose();
  }
}
