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
  Object? _error;
  // What the listeners were told last.
  List<LibraryAlbum>? _toldAlbums;
  LibraryAlbum? _toldSelected;
  Object? _toldError;
  int _reading = 0;
  bool _disposed = false;

  /// The albums, in the library's order; null before they are read and
  /// while the library may not be.
  List<LibraryAlbum>? get albums =>
      library.access.value.canRead ? _albums : null;

  /// The album shown; null exactly when [albums] is, or is empty.
  LibraryAlbum? get selected => library.access.value.canRead ? _selected : null;

  /// What the last [reload] failed with, while no albums are held from
  /// before it; null once another one starts, and while the library may not
  /// be read.
  Object? get error => library.access.value.canRead ? _error : null;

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
  ///
  /// A reading that fails is reported and leaves the albums as they were;
  /// with none it is the [error]. The returned future never fails.
  Future<void> reload() async {
    final reading = ++_reading;
    _error = null;
    _tell();
    final List<LibraryAlbum> read;
    try {
      read = await library.albums();
    } on Object catch (error, stackTrace) {
      if (_disposed || reading != _reading) return;
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'mpx_ui',
          context: ErrorDescription('while reading the library albums'),
        ),
      );
      if (_albums == null) _error = error;
      return _tell();
    }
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
    _error = null;
    _tell();
  }

  void _tell() {
    if (listEquals(albums, _toldAlbums) &&
        selected == _toldSelected &&
        error == _toldError) {
      return;
    }
    _toldAlbums = albums;
    _toldSelected = selected;
    _toldError = error;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    library.access.removeListener(_tell);
    super.dispose();
  }
}
