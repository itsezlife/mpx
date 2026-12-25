import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:mpx_library/src/intake/drop_intake.dart';
import 'package:mpx_library/src/intake/file_intake.dart';
import 'package:web/web.dart' as web;

/// The web's file intake.
Future<FileIntake> $createFileIntake() async => WebFileIntake();

/// The web's drop source, which writes no file.
DropSource? $createDropSource({FutureOr<String> Function()? directory}) =>
    WebDropSource();

/// The web's clipboard reader.
ClipboardReader? $createClipboardReader() => const WebClipboardReader();

IntakeFile _intakeOf(web.File file) => IntakeFile(
  source: IntakeSource.blob(file),
  name: file.name,
  size: file.size,
  mimeType: file.type.isEmpty ? null : file.type,
  modified: DateTime.fromMillisecondsSinceEpoch(file.lastModified),
);

List<IntakeFile> _filesOf(web.FileList? list) => [
  if (list != null)
    for (var i = 0; i < list.length; i++) ?list.item(i).let(_intakeOf),
];

extension<T extends Object> on T? {
  R? let<R>(R Function(T) map) {
    final value = this;
    return value == null ? null : map(value);
  }
}

/// The web's [FileIntake]: a hidden file input with `accept` and
/// `multiple`. Browsers say nothing when the dialog is dismissed (older
/// ones send no `cancel`), so a pick that has answered nothing within
/// [idleAfterFocus] of the window getting its focus back ends empty.
/// Files are blob handles ([IntakeSource.blob] of a `File`). There is no
/// system camera.
final class WebFileIntake implements FileIntake {
  /// Creates the intake.
  WebFileIntake({this.idleAfterFocus = const Duration(milliseconds: 1000)});

  /// How long after the window's focus returns a pick waits for files.
  final Duration idleAfterFocus;

  @override
  bool get canCaptureWithSystemCamera => false;

  @override
  Future<List<IntakeFile>> pickFiles({
    IntakeFilter filter = IntakeFilter.allFiles,
    bool multiple = true,
  }) {
    final done = Completer<List<IntakeFile>>();
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..multiple = multiple
      ..accept = switch (filter) {
        IntakeFilter.allFiles => '',
        IntakeFilter.images => 'image/*',
        IntakeFilter.videos => 'video/*',
        IntakeFilter.imagesAndVideos => 'image/*,video/*',
      };
    input.style.display = 'none';
    Timer? idle;
    void finish(List<IntakeFile> files) {
      if (done.isCompleted) return;
      idle?.cancel();
      input.remove();
      done.complete(files);
    }

    final JSFunction onFocus = ((web.Event _) {
      idle?.cancel();
      idle = Timer(idleAfterFocus, () => finish(const []));
    }).toJS;
    input
      ..addEventListener(
        'change',
        ((web.Event _) => finish(_filesOf(input.files))).toJS,
      )
      ..addEventListener('cancel', ((web.Event _) => finish(const [])).toJS);
    web.window.addEventListener('focus', onFocus);
    unawaited(
      done.future.whenComplete(
        () => web.window.removeEventListener('focus', onFocus),
      ),
    );
    web.document.body?.append(input);
    input.click();
    return done.future;
  }

  @override
  Future<IntakeFile?> captureWithSystemCamera(IntakeCaptureKind kind) =>
      throw UnsupportedError('no system camera on the web');
}

/// The web's [DropSource]: the document's DOM drag events. Enter and leave
/// fire for every nested element; `DropTracker` counts them. A drag that
/// tells no types (Safari, before the drop) is offered as unknown files;
/// items that are not files (links, text) are refused at the drop.
final class WebDropSource implements DropSource {
  /// Creates the source; it listens while [events] has a listener.
  WebDropSource() {
    _events = StreamController<DropEvent>.broadcast(
      onListen: _listen,
      onCancel: _unlisten,
    );
  }

  late final StreamController<DropEvent> _events;
  final Map<String, JSFunction> _handlers = {};

  @override
  Stream<DropEvent> get events => _events.stream;

  /// The page says nothing when a drag is lost, but tells of it several times
  /// a second while the pointer rests.
  @override
  Duration? get watchdog => const Duration(milliseconds: 500);

  /// The document is listened to whole: [child] needs no region, only a place
  /// where [answers] is asked.
  @override
  Widget wrap(Widget child, {DropAnswers? answers}) =>
      _WebDropZone(source: this, answers: answers, child: child);

  _WebDropZoneState? _zone;
  DropOffer _offer = const DropOffer();

  // What the browser shows and does at the pointer: where nothing takes the
  // drag it sends no drop.
  DropAnswer _answer(web.DragEvent event) {
    final answer =
        _zone?.answers?.call(_offer, _positionOf(event)) ?? DropAnswer.take;
    event.dataTransfer?.dropEffect = answer == DropAnswer.ignore
        ? 'none'
        : 'copy';
    return answer;
  }

  void _listen() {
    _handlers
      ..['dragenter'] = ((web.DragEvent event) {
        event.preventDefault();
        _offer = _offerOf(event.dataTransfer);
        _answer(event);
        _events.add(DropEnter(_offer, position: _positionOf(event)));
      }).toJS
      ..['dragover'] = ((web.DragEvent event) {
        // Without it the browser opens the file instead of dropping it.
        event.preventDefault();
        _answer(event);
        _events.add(DropOver(position: _positionOf(event)));
      }).toJS
      ..['dragleave'] = ((web.DragEvent _) {
        _events.add(const DropLeave());
      }).toJS
      ..['drop'] = ((web.DragEvent event) {
        event.preventDefault();
        final at = _positionOf(event);
        if (_answer(event) == DropAnswer.refuse) {
          _events.add(DropRelease(isRefused: true, position: at));
          return;
        }
        final transfer = event.dataTransfer;
        final files = _filesOf(transfer?.files);
        final types = _typesOf(transfer);
        final links =
            files.isEmpty &&
            (types.contains('text/uri-list') || types.contains('text/plain'));
        _events
          ..add(DropRelease(position: at))
          ..add(
            DropDone(
              files,
              refusals: [if (links) DropRefusal.notAFile],
              position: at,
            ),
          );
      }).toJS;
    // A closure: interop members cannot be torn off.
    // ignore: unnecessary_lambdas
    _handlers.forEach(
      (type, handler) => web.document.addEventListener(type, handler),
    );
  }

  void _unlisten() {
    // A closure: interop members cannot be torn off.
    // ignore: unnecessary_lambdas
    _handlers.forEach(
      (type, handler) => web.document.removeEventListener(type, handler),
    );
    _handlers.clear();
  }

  // The page's CSS pixels are the Flutter view's logical pixels when the
  // view fills the window, as it does for a Flutter web app.
  static Offset _positionOf(web.DragEvent event) =>
      Offset(event.clientX.toDouble(), event.clientY.toDouble());

  static List<String> _typesOf(web.DataTransfer? transfer) => [
    if (transfer != null)
      for (final type in transfer.types.toDart) type.toDart,
  ];

  static DropOffer _offerOf(web.DataTransfer? transfer) {
    final types = _typesOf(transfer);
    if (types.isEmpty) return const DropOffer();
    final items = _itemsOf(transfer);
    return DropOffer(
      types: types,
      hasFiles: types.contains('Files'),
      items: items.isEmpty ? null : items,
    );
  }

  // The page learns how many files there are and their types; a folder and a
  // file of no known type both have an empty one. Safari lists nothing. What
  // comes beside a file (a picture's address and markup) is told of it, not
  // one more thing.
  static List<DropOfferItem> _itemsOf(web.DataTransfer? transfer) {
    final list = transfer?.items;
    if (list == null) return const [];
    final items = [for (var i = 0; i < list.length; i++) list[i]];
    final hasFiles = items.any((item) => item.kind == 'file');
    return [
      for (final item in items)
        if (!hasFiles || item.kind == 'file')
          DropOfferItem(
            mimeType: item.type.isEmpty ? null : item.type,
            isLocalFile: item.kind == 'file',
          ),
    ];
  }
}

// Where a region of the page is asked whether it takes the drag.
class _WebDropZone extends StatefulWidget {
  const _WebDropZone({
    required this.source,
    required this.answers,
    required this.child,
  });

  final WebDropSource source;
  final DropAnswers? answers;
  final Widget child;

  @override
  State<_WebDropZone> createState() => _WebDropZoneState();
}

class _WebDropZoneState extends State<_WebDropZone> {
  DropAnswers? get answers => widget.answers;

  @override
  void initState() {
    super.initState();
    widget.source._zone = this;
  }

  @override
  void didUpdateWidget(_WebDropZone old) {
    super.didUpdateWidget(old);
    if (identical(old.source, widget.source)) return;
    if (identical(old.source._zone, this)) old.source._zone = null;
    widget.source._zone = this;
  }

  @override
  void dispose() {
    if (identical(widget.source._zone, this)) widget.source._zone = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The web's [ClipboardReader]: the async clipboard's image items, as blob
/// handles. The browser asks the user the first time.
final class WebClipboardReader implements ClipboardReader {
  /// Creates the reader.
  const WebClipboardReader();

  @override
  Future<List<IntakeFile>> readFiles() async {
    final List<web.ClipboardItem> items;
    try {
      items = (await web.window.navigator.clipboard.read().toDart).toDart;
    } on Object {
      return const [];
    }
    final files = <IntakeFile>[];
    for (final item in items) {
      for (final type in item.types.toDart.map((t) => t.toDart)) {
        if (!type.startsWith('image/')) continue;
        final blob = await item.getType(type).toDart;
        files.add(
          IntakeFile(
            source: IntakeSource.blob(blob),
            name: 'pasted.${type.substring(6)}',
            size: blob.size,
            mimeType: type,
            modified: DateTime.now(),
          ),
        );
        break;
      }
    }
    return files;
  }
}
