import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_library/src/intake/drop_intake.dart';
import 'package:mpx_library/src/intake/file_intake.dart';
import 'package:mpx_library/src/intake/intake_files.dart';
import 'package:mpx_library/src/intake/intake_kind.dart';
import 'package:super_clipboard/super_clipboard.dart' as clipboard;
import 'package:super_drag_and_drop/super_drag_and_drop.dart' as dnd;

/// The native [DropSource]: `super_drag_and_drop`'s drop region around the
/// host's widget ([wrap]).
///
/// | An item | Comes as |
/// | --- | --- |
/// | a local file | itself |
/// | a folder | the files in it ([IntakeFiles.inFolder]) |
/// | a promised file (a browser's picture, a mail attachment) | the file its source writes into [directory] once it is let go; the source may take its time, and [DropDone] waits |
/// | image data | a file written into [directory] |
/// | a link, a text | refused |
///
/// The names, sizes and folders of an offer are read as the drag enters and
/// told with a [DropOver] a moment later.
final class NativeDropSource implements DropSource {
  /// Creates the source.
  NativeDropSource({
    FutureOr<String> Function()? directory,
    this.bringsWindowToFront = true,
    this.promisePatience = const Duration(minutes: 2),
  }) : directory = directory ?? _temporary;

  /// Where the files of pictures and promised files go: a folder that is
  /// there, whose files the host deletes. The system temporary folder by
  /// default.
  final FutureOr<String> Function() directory;

  /// Whether a drop brings the host's window to the front, as the app it was
  /// dragged from still has the keyboard. macOS only: on Windows and Linux
  /// the window stays where it is.
  final bool bringsWindowToFront;

  /// How long the source of a promised file may take to write it; then the
  /// file is [DropRefusal.unreadable].
  final Duration promisePatience;

  static String _temporary() => Directory.systemTemp.path;

  static const MethodChannel _channel = MethodChannel(
    'dev.mpx.library/methods',
  );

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
  Widget wrap(Widget child, {DropAnswers? answers}) => dnd.DropMonitor(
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
        return (answers?.call(offer, at) ?? DropAnswer.take) ==
                DropAnswer.ignore
            ? dnd.DropOperation.none
            : dnd.DropOperation.copy;
      },
      onPerformDrop: (event) async {
        final session = event.session;
        final at = event.position.global;
        final offer = identical(session, _session)
            ? _offer ?? _offerOf(session)
            : _offerOf(session);
        if (answers?.call(offer, at) == DropAnswer.refuse) {
          _forget();
          _events.add(DropRelease(isRefused: true, position: at));
          return;
        }
        await _drop(session, at);
      },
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
      hasFiles:
          types.isEmpty ||
          session.items.any(
            (item) => _isFile(item) || (_facts[item] ?? _toldOf(item)).isBitmap,
          ) ||
          _facts.values.any((facts) => facts.isPromised),
      items: [for (final item in session.items) _facts[item] ?? _toldOf(item)],
    );
  }

  // What the item's formats alone tell.
  static DropOfferItem _toldOf(dnd.DropItem item) => _isFile(item)
      ? const DropOfferItem()
      : DropOfferItem(
          isLocalFile: false,
          mimeType: _Picture.values
              .where((picture) => item.canProvide(picture.format))
              .firstOrNull
              ?.mimeType,
        );

  static bool _isFile(dnd.DropItem item) =>
      item.platformFormats.isEmpty || item.canProvide(dnd.Formats.fileUri);

  static Future<DropOfferItem?> _factsOf(clipboard.DataReader reader) async {
    final path = await _pathOf(reader);
    if (path == null) return _promisedFactsOf(reader);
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

  static Future<DropOfferItem?> _promisedFactsOf(
    clipboard.DataReader reader,
  ) async {
    if (await reader.getVirtualFileReceiver() == null) return null;
    return DropOfferItem(
      name: await reader.getSuggestedName(),
      mimeType: _Picture.values
          .where((picture) => reader.isVirtual(picture.format))
          .firstOrNull
          ?.mimeType,
      isLocalFile: false,
      isPromised: true,
    );
  }

  // Answers the system as soon as everything it holds is read: a promised
  // file is written by its source after that, and would wait for the answer.
  Future<void> _drop(dnd.DropSession session, Offset at) async {
    final items = [...session.items];
    _forget();
    final release = DropRelease(position: at);
    _events.add(release);
    if (bringsWindowToFront && defaultTargetPlatform == TargetPlatform.macOS) {
      unawaited(_channel.invokeMethod<void>('bringToFront'));
    }
    final taken = await Future.wait([
      for (final item in items) _takenOf(item.dataReader),
    ]);
    unawaited(_tell(taken, release));
  }

  Future<void> _tell(List<_Taken> taken, DropRelease release) async {
    final files = <IntakeFile>[];
    final refusals = <DropRefusal>[];
    for (final item in taken) {
      final (read, refusal) = await item.files;
      files.addAll(read);
      if (refusal != null) refusals.add(refusal);
    }
    _events.add(
      DropDone(
        files,
        refusals: refusals,
        release: release,
        position: release.position,
      ),
    );
  }

  Future<_Taken> _takenOf(clipboard.DataReader? reader) async {
    if (reader == null) return _Taken.refused(DropRefusal.notAFile);
    try {
      if (await _pathOf(reader) case final told?) return await _localOf(told);
      if (await reader.getVirtualFileReceiver() case final receiver?) {
        return await _promisedOf(receiver);
      }
      final picture = _Picture.of(reader);
      if (picture == null) return _Taken.refused(DropRefusal.notAFile);
      final file = await picture.read(reader, await directory());
      return file == null
          ? _Taken.refused(DropRefusal.unreadable)
          : _Taken.of([file]);
    } on Object {
      return _Taken.refused(DropRefusal.unreadable);
    }
  }

  static Future<_Taken> _localOf(String told) async {
    final path = _named(told);
    if (FileSystemEntity.isDirectorySync(path)) {
      final files = await IntakeFiles.inFolder(path);
      return files.isEmpty
          ? _Taken.refused(DropRefusal.emptyFolder)
          : _Taken.of(files);
    }
    final file = await IntakeFiles.fromPath(path);
    return file == null
        ? _Taken.refused(DropRefusal.unreadable)
        : _Taken.of([file]);
  }

  // The source names its file itself, so each is written into a temporary
  // folder of its own and then moved to a name no other has. The source is asked before this
  // returns: it hears nothing once the system has its answer to the drop.
  Future<_Taken> _promisedOf(clipboard.VirtualFileReceiver receiver) async {
    final target = await directory();
    final own = await Directory.systemTemp.createTemp('drop-');
    final (copied, _) = receiver.copyVirtualFile(targetFolder: own.path);
    return _Taken(_moved(copied.timeout(promisePatience), own, target));
  }

  static Future<_Read> _moved(
    Future<String> copied,
    Directory own,
    String target,
  ) async {
    try {
      final path = await copied;
      final name = path.split(Platform.pathSeparator).last;
      final to = '$target${Platform.pathSeparator}${_Picture.unique()}-$name';
      File moved;
      try {
        moved = await File(path).rename(to);
      } on FileSystemException {
        // On another volume.
        moved = await File(path).copy(to);
      }
      final stat = moved.statSync();
      return (
        [
          IntakeFile(
            source: IntakeSource.path(moved.path),
            name: name,
            size: stat.size,
            mimeType: IntakeKind.mimeOf(name),
            modified: stat.modified,
          ),
        ],
        null,
      );
    } on Object {
      return (const <IntakeFile>[], DropRefusal.unreadable);
    } finally {
      try {
        await own.delete(recursive: true);
      } on FileSystemException {
        // An empty folder left behind.
      }
    }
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

// What an item gave, and why nothing where it gave none.
typedef _Read = (List<IntakeFile> files, DropRefusal? refusal);

// An item the system holds no more: its files are here, or its source is
// writing them.
final class _Taken {
  const _Taken(this.files);

  _Taken.of(List<IntakeFile> files) : this(Future.value((files, null)));

  _Taken.refused(DropRefusal refusal)
    : this(Future.value((const <IntakeFile>[], refusal)));

  final Future<_Read> files;
}

// The kinds of image data the system hands over, written to files of ours.
enum _Picture {
  gif(clipboard.Formats.gif, 'image/gif', 'gif'),
  webp(clipboard.Formats.webp, 'image/webp', 'webp'),
  heic(clipboard.Formats.heic, 'image/heic', 'heic'),
  jpeg(clipboard.Formats.jpeg, 'image/jpeg', 'jpg'),
  png(clipboard.Formats.png, 'image/png', 'png'),
  bmp(clipboard.Formats.bmp, 'image/bmp', 'bmp'),
  tiff(clipboard.Formats.tiff, 'image/tiff', 'tiff');

  const _Picture(this.format, this.mimeType, this.extension);

  // The one the source itself put first. TIFF comes last: it is sent as a
  // file, and the system makes a PNG of it.
  static _Picture? of(clipboard.DataReader reader) {
    final formats = reader.getFormats([
      for (final picture in values) picture.format,
    ]);
    final own = formats.where(
      (format) => format != tiff.format && !reader.isSynthesized(format),
    );
    final best =
        own.firstOrNull ??
        formats.where((format) => format != tiff.format).firstOrNull ??
        formats.firstOrNull;
    return values.where((picture) => picture.format == best).firstOrNull;
  }

  static int _count = 0;

  // No two files taken in one moment have the same name.
  static String unique() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_count++}';

  final clipboard.FileFormat format;
  final String mimeType;
  final String extension;

  // The picture in a file of [directory]; null when it cannot be read.
  Future<IntakeFile?> read(clipboard.DataReader reader, String directory) {
    final done = Completer<IntakeFile?>();
    final progress = reader.getFile(format, (file) async {
      try {
        final bytes = await file.readAll();
        done.complete(
          bytes.isEmpty
              ? null
              : await IntakeFiles.fromBytes(
                  bytes,
                  mimeType: mimeType,
                  directory: directory,
                  name: file.fileName ?? 'image-${unique()}.$extension',
                ),
        );
      } on Object {
        done.complete(null);
      } finally {
        file.close();
      }
    }, onError: (_) => done.complete(null));
    return progress == null ? Future.value() : done.future;
  }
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
      if (await _Picture.of(item)?.read(item, directory) case final file?) {
        files.add(file);
      }
    }
    return files;
  }
}
