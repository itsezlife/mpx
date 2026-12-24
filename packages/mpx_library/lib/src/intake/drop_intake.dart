import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_library/src/intake/file_intake.dart';
import 'package:mpx_library/src/intake/intake_kind.dart';

/// One thing a drag carries, as far as the platform tells it before the
/// drop. What it does not tell is null: nothing here is guessed.
@immutable
final class DropOfferItem {
  /// Describes an item.
  const DropOfferItem({
    this.mimeType,
    this.name,
    this.size,
    this.isFolder,
    this.isLocalFile = true,
    this.isPromised = false,
  });

  /// The MIME type, when told.
  final String? mimeType;

  /// The file name, when told.
  final String? name;

  /// The size in bytes, when told.
  final int? size;

  /// Whether it is a folder; null when the platform does not tell.
  final bool? isFolder;

  /// Whether it is a file or a folder on this device. A link, a text or a
  /// picture without a file is not.
  final bool isLocalFile;

  /// Whether its source writes it as a file only once it is let go, as a
  /// browser does with a picture and a mail program with an attachment. Such
  /// an item is no [isLocalFile] yet, and is taken all the same.
  final bool isPromised;

  /// Whether it is a picture that is no file on this device: image data, or a
  /// promised picture. Let go, it is written to a file.
  bool get isBitmap =>
      !isLocalFile &&
      switch (kind) {
        IntakeKind.photo || IntakeKind.animation => true,
        _ => false,
      };

  /// Whether a drop takes it at all: a link or a text is not taken.
  bool get isTakeable => isLocalFile || isPromised || isBitmap;

  /// What it would be sent as, by its type and name; null while neither is
  /// told, and for a folder.
  IntakeKind? get kind =>
      (mimeType == null && name == null) || (isFolder ?? false)
      ? null
      : IntakeKind.classify(mimeType: mimeType, name: name);

  @override
  bool operator ==(Object other) =>
      other is DropOfferItem &&
      other.mimeType == mimeType &&
      other.name == name &&
      other.size == size &&
      other.isFolder == isFolder &&
      other.isLocalFile == isLocalFile &&
      other.isPromised == isPromised;

  @override
  int get hashCode =>
      Object.hash(mimeType, name, size, isFolder, isLocalFile, isPromised);

  @override
  String toString() =>
      'DropOfferItem(${name ?? '?'}, ${mimeType ?? '?'}, ${size ?? '?'} B'
      '${(isFolder ?? false) ? ', folder' : ''}'
      '${isPromised
          ? ', promised'
          : isLocalFile
          ? ''
          : ', no file'})';
}

/// What a drag over the host's window brings, as far as the platform tells
/// before the drop.
///
/// An offer may get better while the drag goes on ([DropOver.offer]): names
/// and sizes are read after the drag has entered. Which facts there are:
///
/// | | macOS, Windows, Linux | Web | Web, Safari |
/// | --- | --- | --- | --- |
/// | how many | yes | yes | no |
/// | name, size, folder | yes, a moment after the enter | no | no |
/// | MIME type | by the name | yes, but not of a folder | no |
///
/// The keyboard's modifiers are not told anywhere.
@immutable
final class DropOffer {
  /// Describes an offer.
  const DropOffer({this.types = const [], this.hasFiles = true, this.items});

  /// The MIME types (or platform type names) the drag carries; empty when the
  /// platform tells none, as Safari does before a drop.
  final List<String> types;

  /// Whether the drag carries files at all, or pictures that become files; a
  /// text or link drag does not.
  final bool hasFiles;

  /// What it carries, one by one; null when the platform does not tell how
  /// many there are.
  final List<DropOfferItem>? items;

  /// How many things it carries; null when the platform does not tell.
  int? get count => items?.length;

  @override
  bool operator ==(Object other) =>
      other is DropOffer &&
      listEquals(other.types, types) &&
      other.hasFiles == hasFiles &&
      listEquals(other.items, items);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(types), hasFiles, switch (items) {
        final items? => Object.hashAll(items),
        null => null,
      });

  @override
  String toString() =>
      'DropOffer($types, files: $hasFiles, items: ${items ?? '?'})';
}

/// One step of a drag over the window, as a drop source reports it.
///
/// [position] is the pointer in global logical coordinates when the
/// platform tells it (on over and drop everywhere; on enter where the
/// platform gives one); `IntakeDropRegion` turns it local to the region, so
/// a host with zones in the region (a "send as files" and a "send as media"
/// half) knows which one the drag is over and which one took the drop.
@immutable
sealed class DropEvent {
  const DropEvent({this.position});

  /// The pointer, global logical coordinates; null when the platform did
  /// not tell.
  final Offset? position;
}

/// A drag entered the window, or a nested element of it.
final class DropEnter extends DropEvent {
  /// Creates the event.
  const DropEnter(this.offer, {super.position});

  /// What the drag brings.
  final DropOffer offer;
}

/// A drag moved over the window, or the source learned more of it.
final class DropOver extends DropEvent {
  /// Creates the event.
  const DropOver({super.position, this.offer});

  /// What the drag brings, when more of it is known than at the last event;
  /// null when nothing changed.
  final DropOffer? offer;
}

/// A drag left the window, or a nested element of it.
final class DropLeave extends DropEvent {
  /// Creates the event.
  const DropLeave();
}

/// The drag was let go over the window. The drag itself is over; its files are
/// being read, and a [DropDone] with them follows, unless it was let go where
/// the region [DropAnswer.refuse]s it ([isRefused]): then nothing is read.
final class DropRelease extends DropEvent {
  /// Creates the event.
  const DropRelease({this.isRefused = false, super.position});

  /// Whether the region refuses it there.
  final bool isRefused;
}

/// A drag was dropped: the files it carried ([files]), and why the items that
/// gave none did not ([refusals]).
final class DropDone extends DropEvent {
  /// Creates the event.
  const DropDone(
    this.files, {
    this.refusals = const [],
    this.release,
    super.position,
  });

  /// The files dropped, those written for pictures without one among them.
  final List<IntakeFile> files;

  /// Why each item that gave no file was refused.
  final List<DropRefusal> refusals;

  /// The release these files belong to: a drop let go later may be read
  /// first. Null from a source that does not tell; then it is the last one.
  final DropRelease? release;
}

/// What a region answers a drag with, at one place in it.
enum DropAnswer {
  /// Takes it: the pointer shows a copy, and a release there is a drop.
  take,

  /// Does not take it and says why once it is let go: the system shows what
  /// it shows for [take], as it tells of no release anywhere else; nothing is
  /// read, and [IntakeDropRegion.onRefused] hears of it.
  refuse,

  /// Has nothing there to let go on: the pointer shows that nothing is taken,
  /// a release is not told, and the drag goes on.
  ignore,
}

/// What becomes of a drag of [offer] if it were let go at [position] (global
/// logical coordinates; null when the platform did not tell).
typedef DropAnswers = DropAnswer Function(DropOffer offer, Offset? position);

/// Reports drags over the host's window: `super_drag_and_drop`'s drop
/// region on native platforms, the web's DOM events, or `FakeDropSource`.
///
/// A source feeds one region: a second region takes a source of its own.
abstract interface class DropSource {
  /// The drag events, in order. Broadcast.
  Stream<DropEvent> get events;

  /// How long a drag may tell nothing before it counts as gone; null where
  /// the platform tells every end of a drag. Such a platform is also silent
  /// while the pointer rests, so silence means nothing there.
  Duration? get watchdog;

  /// Puts [child] where drags are taken: the native drop region around it,
  /// or little more than [child] where the source listens to the whole window
  /// (the web's document).
  ///
  /// [answers] is asked on every move, for the pointer's shape and for the
  /// drop ([DropAnswer]). Without it every place takes.
  Widget wrap(Widget child, {DropAnswers? answers});
}

/// Whether a drag is over the window, from the raw events of a
/// [DropSource].
///
/// DOM drags enter and leave every nested element, so [active] counts
/// enters against leaves instead of trusting one leave. A drag that leaves
/// the window without a leave event (the pointer left too fast, the source
/// app crashed) would keep [active] on, so a [watchdog] turns it off when no
/// event came for that long. A drag that was only silent (a busy page) goes
/// on with its next move.
final class DropTracker extends ChangeNotifier {
  /// Creates a tracker; [watchdog] is the source's own
  /// ([DropSource.watchdog]), null for none.
  DropTracker({this.watchdog});

  /// How long without an event ends a drag; null when only the source does.
  final Duration? watchdog;

  int _depth = 0;
  DropOffer? _offer;
  // What the drag the watchdog ended had brought: its next move goes on.
  DropOffer? _silenced;
  Offset? _position;
  Timer? _timer;

  /// Whether a drag is over the window.
  bool get active => _offer != null;

  /// What the active drag brings; null when none is.
  DropOffer? get offer => _offer;

  /// Where the active drag's pointer is (global), when known.
  Offset? get position => _position;

  // Drops let go whose files have not come yet.
  int _awaited = 0;

  /// Whether files of a drop already let go are still to come.
  bool get awaitsFiles => _awaited > 0;

  /// Feeds one event.
  void add(DropEvent event) {
    switch (event) {
      case DropEnter(:final offer, :final position):
        if (_silenced != null) _depth = 0;
        _silenced = null;
        _depth++;
        // A nested element's enter tells the same drag again.
        _show(_offer ?? offer, position);
      case DropOver(:final offer, :final position):
        final current = _offer ?? _silenced;
        if (current == null) {
          // A platform may tell where before it tells what.
          _position = position ?? _position;
          return;
        }
        _silenced = null;
        _show(offer ?? current, position);
      case DropLeave():
        if (_depth > 0) _depth--;
        if (_depth == 0) _end();
      case DropRelease(:final isRefused):
        if (!isRefused) _awaited++;
        _depth = 0;
        _end();
      case DropDone():
        // The files of an earlier drop: a drag that came since goes on.
        if (_awaited > 0) {
          _awaited--;
          return;
        }
        _depth = 0;
        _end();
    }
  }

  void _show(DropOffer offer, Offset? position) {
    if (watchdog case final watchdog?) {
      _timer?.cancel();
      _timer = Timer(watchdog, _silence);
    }
    final next = position ?? _position;
    if (_offer == offer && _position == next) return;
    _offer = offer;
    _position = next;
    notifyListeners();
  }

  void _silence() {
    final offer = _offer;
    final depth = _depth;
    _end();
    _silenced = offer;
    _depth = depth;
  }

  void _end() {
    _timer?.cancel();
    _timer = null;
    _silenced = null;
    _position = null;
    if (_offer == null) return;
    _offer = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// A drag over a drop region: what it brings, and where the pointer is in
/// the region (local logical coordinates; null when the platform did not
/// tell yet).
@immutable
final class DropHover {
  /// Describes the drag.
  const DropHover(this.offer, this.position);

  /// What the drag brings.
  final DropOffer offer;

  /// The pointer, local to the region.
  final Offset? position;

  @override
  String toString() => 'DropHover($offer, $position)';
}

/// Files dropped on a drop region, and where (local to the region).
@immutable
final class IntakeDrop {
  /// Describes a drop.
  const IntakeDrop(this.files, this.position, {this.release});

  /// The local files taken.
  final List<IntakeFile> files;

  /// Where the drop landed, local to the region; null when the platform
  /// did not tell.
  final Offset? position;

  /// The very drag [IntakeDropRegion.onRelease] was called with for these
  /// files, for a host that remembered something of it.
  final DropHover? release;

  @override
  String toString() => 'IntakeDrop(${files.length} files at $position)';
}

/// Why a dropped item was not taken.
enum DropRefusal {
  /// It was not a file, nor a picture that could become one (a link, a remote
  /// URL, text).
  notAFile,

  /// It was larger than the host's ceiling.
  tooLarge,

  /// It could not be read, or its source never delivered it.
  unreadable,

  /// It was a folder with no file to take in it.
  emptyFolder,

  /// The region takes nothing where the drag was let go
  /// ([DropAnswer.refuse]).
  notHere,
}

/// A region of the host's window that takes dropped files: it shows
/// [builder]'s child with whether a drag is over it, and hands the dropped
/// local files to [onDrop].
///
/// Files, and pictures without one, which come as a file of their own; other
/// items are refused, and so are files over [maxFileBytes]. [onRefused] hears
/// of each. The drag's types are whatever the platform tells; a drag that
/// tells none is offered as unknown files.
///
/// A host with zones in the region says with [answers] what becomes of a drag
/// where it is, hears of the release at once ([onRelease]) and of the files
/// once they are read ([onDrop]).
class IntakeDropRegion extends StatefulWidget {
  /// Creates the region over [source].
  const IntakeDropRegion({
    required this.source,
    required this.onDrop,
    required this.builder,
    this.answers,
    this.onHover,
    this.onRelease,
    this.maxFileBytes,
    this.onRefused,
    super.key,
  });

  /// Where the drag events come from.
  final DropSource source;

  /// Called with the dropped files that passed.
  final ValueChanged<IntakeDrop> onDrop;

  /// Builds the region, with the drag over it (null when none is): what it
  /// brings and where its pointer is in the region.
  final Widget Function(BuildContext context, DropHover? hover) builder;

  /// What becomes of the drag where it is now; null for a region that takes
  /// it everywhere. The drag stays over the region whatever the answer.
  final DropAnswer Function(DropHover hover)? answers;

  /// Called as a drag comes over the region, moves or tells more of itself,
  /// and with null once it is gone: for what is timed by the pointer, where
  /// [builder] is for what is shown.
  final ValueChanged<DropHover?>? onHover;

  /// Called as the drag is let go, before its files are read and before
  /// [builder] is told that no drag is over the region; [onDrop] follows with
  /// what passed.
  final ValueChanged<DropHover>? onRelease;

  /// The largest file taken, in bytes; null for no ceiling.
  final int? maxFileBytes;

  /// Called for each item refused, with why; once for a whole drag let go
  /// where the region refuses it ([DropRefusal.notHere]).
  final void Function(DropRefusal reason, IntakeFile? file)? onRefused;

  @override
  State<IntakeDropRegion> createState() => _IntakeDropRegionState();
}

class _IntakeDropRegionState extends State<IntakeDropRegion> {
  late DropTracker _tracker = _newTracker();
  StreamSubscription<DropEvent>? _subscription;
  final Expando<DropHover> _releases = Expando();
  DropHover? _lastRelease;

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void didUpdateWidget(IntakeDropRegion old) {
    super.didUpdateWidget(old);
    if (identical(old.source, widget.source)) return;
    unawaited(_subscription?.cancel());
    _tracker.dispose();
    _tracker = _newTracker();
    _subscribe();
  }

  DropTracker _newTracker() {
    final tracker = DropTracker(watchdog: widget.source.watchdog);
    return tracker..addListener(() => widget.onHover?.call(_hoverOf(tracker)));
  }

  DropHover? _hoverOf(DropTracker tracker) => switch (tracker.offer) {
    final offer? => DropHover(offer, _local(tracker.position)),
    null => null,
  };

  void _subscribe() {
    _subscription = widget.source.events.listen((event) {
      if (event case DropRelease(isRefused: true)) {
        widget.onRefused?.call(DropRefusal.notHere, null);
      } else if (event is DropRelease ||
          // A source that tells no release lets go as it hands the files over.
          (event is DropDone && !_tracker.awaitsFiles)) {
        _release(event);
      }
      _tracker.add(event);
      if (event is DropDone) _take(event);
    });
  }

  void _release(DropEvent event) {
    if (_tracker.offer case final offer?) {
      final hover = DropHover(
        offer,
        _local(event.position ?? _tracker.position),
      );
      _releases[event] = _lastRelease = hover;
      widget.onRelease?.call(hover);
    }
  }

  DropAnswer _answer(DropOffer offer, Offset? position) =>
      widget.answers?.call(DropHover(offer, _local(position))) ??
      DropAnswer.take;

  void _take(DropDone drop) {
    for (final reason in drop.refusals) {
      widget.onRefused?.call(reason, null);
    }
    final ceiling = widget.maxFileBytes;
    final taken = <IntakeFile>[];
    for (final file in drop.files) {
      if (ceiling != null && file.size > ceiling) {
        widget.onRefused?.call(DropRefusal.tooLarge, file);
      } else {
        taken.add(file);
      }
    }
    if (taken.isNotEmpty) {
      widget.onDrop(
        IntakeDrop(
          taken,
          _local(drop.position),
          release: switch (drop.release) {
            final release? => _releases[release],
            null => _lastRelease,
          },
        ),
      );
    }
  }

  Offset? _local(Offset? global) {
    final box = context.findRenderObject() as RenderBox?;
    if (global == null || box == null || !box.hasSize) return null;
    return box.globalToLocal(global);
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    _tracker.dispose();
    super.dispose();
  }

  // The source's region is built once, not on every move: a native one
  // registers its types again each time.
  @override
  Widget build(BuildContext context) => widget.source.wrap(
    ListenableBuilder(
      listenable: _tracker,
      builder: (context, _) => widget.builder(context, _hoverOf(_tracker)),
    ),
    answers: _answer,
  );
}

/// Reads files and image data from the system clipboard: `super_clipboard`
/// on native platforms, the web's async clipboard, or `FakeClipboardReader`.
abstract interface class ClipboardReader {
  /// The files on the clipboard, and its image data written to local files
  /// (memory on the web); empty when it holds neither.
  Future<List<IntakeFile>> readFiles();
}
