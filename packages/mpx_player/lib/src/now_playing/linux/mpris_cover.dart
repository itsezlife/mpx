import 'dart:io';

import 'package:mpx_player/src/now_playing/now_playing_details.dart';

/// Where the desktop finds the picture of an item: it takes an address only, so
/// one in memory is a file for as long as it is shown.
final class MprisCover {
  /// Creates it for an app run in [_environment].
  MprisCover(this._environment);

  final Map<String, String> _environment;
  NowPlayingCover? _cover;
  String? _address;
  Directory? _directory;

  /// The address of [cover].
  String? addressOf(NowPlayingCover? cover) =>
      cover == _cover ? _address : null;

  /// Makes [cover] the one that has an address, and takes back the last.
  Future<void> prepare(NowPlayingCover? cover) async {
    if (cover == _cover) return;
    final last = _directory;
    _directory = null;
    _cover = cover;
    _address = null;
    _address = switch (cover) {
      null => null,
      NowPlayingCover$Uri(:final uri) => '$uri',
      NowPlayingCover$File(:final path) => '${Uri.file(path)}',
      NowPlayingCover$Bytes(:final bytes) => await _write(bytes),
    };
    try {
      await last?.delete(recursive: true);
    } on FileSystemException {
      // Somebody else took it away.
      return;
    }
  }

  Future<String?> _write(List<int> bytes) async {
    try {
      // Its user's alone, and new for every picture: a panel keeps one by its
      // address.
      final directory = _directory = await _home.createTemp('mpx-cover-');
      final file = await File('${directory.path}/cover').writeAsBytes(bytes);
      return '${file.uri}';
    } on FileSystemException {
      // No room: the desktop shows its stand-in.
      return null;
    }
  }

  // A Flatpak shares one folder with the desktop under the same path.
  Directory get _home => switch (_environment) {
    {'XDG_RUNTIME_DIR': final path, 'FLATPAK_ID': final id} => Directory(
      '$path/app/$id',
    ),
    {'XDG_RUNTIME_DIR': final path} => Directory(path),
    _ => Directory.systemTemp,
  };
}
