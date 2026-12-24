import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mpx_library/src/intake/drop_intake.dart';
import 'package:mpx_library/src/intake/file_intake.dart';

/// A [DropSource] a test drives: [add] puts drag events out as the platform
/// would.
final class FakeDropSource implements DropSource {
  /// Creates a source, silent while the pointer rests unless it has a
  /// [watchdog].
  FakeDropSource({this.watchdog});

  final StreamController<DropEvent> _events =
      StreamController<DropEvent>.broadcast(sync: true);
  DropAccepts? _accepts;

  @override
  final Duration? watchdog;

  @override
  Stream<DropEvent> get events => _events.stream;

  @override
  Widget wrap(Widget child, {DropAccepts? accepts}) {
    _accepts = accepts;
    return child;
  }

  /// Whether the region would take [offer] at [at] (global), as the system
  /// asks for the pointer's shape.
  bool accepts(DropOffer offer, Offset? at) =>
      _accepts?.call(offer, at) ?? true;

  /// Reports [event].
  void add(DropEvent event) => _events.add(event);

  /// Reports a whole drag of [files] at [at] (global): enter, over, release
  /// and drop; a leave in place of the last two where the region does not take
  /// it. [offer] is what the drag tells before the drop.
  void drop(
    List<IntakeFile> files, {
    int refused = 0,
    Offset at = Offset.zero,
    DropOffer offer = const DropOffer(types: ['Files']),
  }) {
    add(DropEnter(offer, position: at));
    add(DropOver(position: at));
    if (!accepts(offer, at)) return add(const DropLeave());
    add(DropRelease(position: at));
    add(DropDone(files, refused: refused, position: at));
  }

  /// Ends the source.
  Future<void> close() => _events.close();
}

/// A [ClipboardReader] over files a test puts on its clipboard.
final class FakeClipboardReader implements ClipboardReader {
  /// Creates a reader whose clipboard holds [files].
  FakeClipboardReader([List<IntakeFile> files = const []])
    : files = List.of(files);

  /// What the clipboard holds.
  List<IntakeFile> files;

  /// How many times [readFiles] ran.
  int reads = 0;

  @override
  Future<List<IntakeFile>> readFiles() async {
    reads++;
    return List.unmodifiable(files);
  }
}
