import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:mpx_library/src/intake/drop_intake.dart';
import 'package:mpx_library/src/intake/file_intake.dart';
import 'package:mpx_library/src/intake/intake_files.dart';
import 'package:super_clipboard/super_clipboard.dart' as clipboard;
import 'package:super_drag_and_drop/super_drag_and_drop.dart' as dnd;

/// The native [DropSource]: `super_drag_and_drop`'s drop region around the
/// host's widget ([wrap]). Items are taken as local file URIs, a folder as
/// the files in it ([IntakeFiles.inFolder]); an item that is neither (a link,
/// text, a promised file) is refused.
///
/// The names, sizes and folders of an offer are read as the drag enters and
/// told with a [DropOver] a moment later.
final class NativeDropSource implements DropSource {
  final StreamController<DropEvent> _events =
      StreamController<DropEvent>.broadcast(sync: true);

  // The drag over the region, and what was read of its items.
  dnd.DropSession? _session;
  final Map<dnd.DropItem, DropOfferItem> _facts = Map.identity();
  final Set<dnd.DropItem> _asked = Set.identity();
  DropOffer? _offer;

  @override
  Stream<DropEvent> get events => _events.stream;

  /// None: the system tells every leave, and says nothing while the pointer
  /// rests.
  @override
  Duration? get watchdog => null;

  // The plugin ends a drag for its region where the region takes nothing, and
  // tells it no leave after that. The monitor hears of every move and of the
  // leave whatever the region answered.
  @override
  Widget wrap(Widget child, {DropAccepts? accepts}) => dnd.DropMonitor(
    formats: dnd.Formats.standardFormats,
    hitTestBehavior: HitTestBehavior.opaque,
    onDropOver: (event) {
      if (!event.isInside) _leave();
    },
    onDropLeave: (_) => _leave(),
    onDropEnded: (_) => _leave(),
    child: dnd.DropRegion(
      formats: dnd.Formats.standardFormats,
      hitTestBehavior: HitTestBehavior.opaque,
      onDropOver: (event) {
        final session = event.session;
        if (!session.allowedOperations.contains(dnd.DropOperation.copy)) {
          _leave();
          return dnd.DropOperation.none;
        }
        final at = event.position.global;
        final offer = _move(session, at);
        return accepts?.call(offer, at) ?? true
            ? dnd.DropOperation.copy
            : dnd.DropOperation.none;
      },
      onPerformDrop: (event) => _drop(event.session, event.position.global),
      child: child,
    ),
  );

  DropOffer _move(dnd.DropSession session, Offset at) {
    if (!identical(session, _session)) {
      _leave();
      _session = session;
    }
    final before = _offer;
    final offer = _offer = _offerOf(session);
    _events.add(
      before == null
          ? DropEnter(offer, position: at)
          : DropOver(position: at, offer: offer == before ? null : offer),
    );
    unawaited(_learn(session));
    return offer;
  }

  void _leave() {
    if (_session == null) return;
    _forget();
    _events.add(const DropLeave());
  }

  void _forget() {
    _session = null;
    _offer = null;
    _facts.clear();
    _asked.clear();
  }

  // Reads what is not known yet of the session's items, and tells it once.
  Future<void> _learn(dnd.DropSession session) async {
    final asked = [
      for (final item in session.items)
        if (item.dataReader case final reader? when _asked.add(item))
          (item, reader),
    ];
    if (asked.isEmpty) return;
    final facts = await Future.wait([
      for (final (_, reader) in asked) _factsOf(reader),
    ]);
    // The drag has gone meanwhile, or was let go.
    if (!identical(session, _session)) return;
    for (final (index, (item, _)) in asked.indexed) {
      if (facts[index] case final known?) _facts[item] = known;
    }
    final offer = _offerOf(session);
    if (offer == _offer) return;
    _offer = offer;
    _events.add(DropOver(offer: offer));
  }

  DropOffer _offerOf(dnd.DropSession session) {
    final types = [for (final item in session.items) ...item.platformFormats];
    return DropOffer(
      types: types,
      hasFiles: types.isEmpty || session.items.any(_isFile),
      items: [
        for (final item in session.items)
          _facts[item] ?? DropOfferItem(isLocalFile: _isFile(item)),
      ],
    );
  }

  static bool _isFile(dnd.DropItem item) =>
      item.platformFormats.isEmpty || item.canProvide(dnd.Formats.fileUri);

  static Future<DropOfferItem?> _factsOf(clipboard.DataReader reader) async {
    final path = await _pathOf(reader);
    if (path == null) return null;
    final isFolderPath = path.endsWith(Platform.pathSeparator);
    final name = _named(path).split(Platform.pathSeparator).last;
    final stat = await FileStat.stat(path);
    return switch (stat.type) {
      FileSystemEntityType.directory => DropOfferItem(
        name: name,
        isFolder: true,
      ),
      // The system may not let it be read before it is let go.
      FileSystemEntityType.notFound => DropOfferItem(
        name: name,
        isFolder: isFolderPath ? true : null,
      ),
      _ => DropOfferItem(name: name, size: stat.size, isFolder: false),
    };
  }

  Future<void> _drop(dnd.DropSession session, Offset at) async {
    _forget();
    _events.add(DropRelease(position: at));
    final files = <IntakeFile>[];
    var refused = 0;
    for (final item in session.items) {
      final taken = await _filesOf(item.dataReader);
      if (taken == null) {
        refused++;
      } else {
        files.addAll(taken);
      }
    }
    _events.add(DropDone(files, refused: refused, position: at));
  }

  // The file, or the files of the folder; null for what is neither.
  static Future<List<IntakeFile>?> _filesOf(
    clipboard.DataReader? reader,
  ) async {
    final told = reader == null ? null : await _pathOf(reader);
    if (told == null) return null;
    final path = _named(told);
    if (FileSystemEntity.isDirectorySync(path)) {
      return IntakeFiles.inFolder(path);
    }
    final file = await IntakeFiles.fromPath(path);
    return file == null ? null : [file];
  }

  static Future<String?> _pathOf(clipboard.DataReader reader) async {
    if (!reader.canProvide(dnd.Formats.fileUri)) return null;
    final done = Completer<Uri?>();
    final progress = reader.getValue<Uri>(
      dnd.Formats.fileUri,
      done.complete,
      onError: (_) => done.complete(null),
    );
    if (progress == null) return null;
    final uri = await done.future;
    if (uri == null || !uri.isScheme('file')) return null;
    return uri.toFilePath();
  }

  // A folder's path ends with a separator, which leaves it without a name.
  static String _named(String path) =>
      path.length > 1 && path.endsWith(Platform.pathSeparator)
      ? path.substring(0, path.length - 1)
      : path;
}

/// The native [ClipboardReader]: `super_clipboard`'s system clipboard.
/// File URIs come back as their files; image data is written into
/// [directory] (the system temporary folder by default) on the IO threads.
final class NativeClipboardReader implements ClipboardReader {
  /// Creates the reader.
  NativeClipboardReader({String? directory})
    : directory = directory ?? Directory.systemTemp.path;

  /// Where pasted image data is written.
  final String directory;

  static const List<(clipboard.FileFormat, String)> _images = [
    (clipboard.Formats.png, 'image/png'),
    (clipboard.Formats.jpeg, 'image/jpeg'),
    (clipboard.Formats.gif, 'image/gif'),
    (clipboard.Formats.webp, 'image/webp'),
    (clipboard.Formats.heic, 'image/heic'),
    (clipboard.Formats.tiff, 'image/tiff'),
  ];

  @override
  Future<List<IntakeFile>> readFiles() async {
    final system = clipboard.SystemClipboard.instance;
    if (system == null) return const [];
    final reader = await system.read();
    final files = <IntakeFile>[];
    for (final item in reader.items) {
      if (item.canProvide(clipboard.Formats.fileUri)) {
        final uri = await item.readValue(clipboard.Formats.fileUri);
        if (uri != null && uri.isScheme('file')) {
          final file = await IntakeFiles.fromPath(uri.toFilePath());
          if (file != null) files.add(file);
          continue;
        }
      }
      for (final (format, mime) in _images) {
        if (!item.canProvide(format)) continue;
        final done = Completer<IntakeFile?>();
        final progress = item.getFile(format, (file) async {
          try {
            final bytes = await file.readAll();
            done.complete(
              await IntakeFiles.fromBytes(
                bytes,
                mimeType: mime,
                directory: directory,
                name: file.fileName,
              ),
            );
          } on Object {
            done.complete(null);
          } finally {
            file.close();
          }
        }, onError: (_) => done.complete(null));
        if (progress == null) continue;
        final file = await done.future;
        if (file != null) files.add(file);
        break;
      }
    }
    return files;
  }
}
