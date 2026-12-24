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
      other.isLocalFile == isLocalFile;

  @override
  int get hashCode => Object.hash(mimeType, name, size, isFolder, isLocalFile);

  @override
  String toString() =>
      'DropOfferItem(${name ?? '?'}, ${mimeType ?? '?'}, ${size ?? '?'} B'
      '${(isFolder ?? false) ? ', folder' : ''}'
      '${isLocalFile ? '' : ', no file'})';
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

  /// Whether the drag carries files at all; a text or link drag does not.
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
  int get hashCode => Object.hash(
    Object.hashAll(types),
    hasFiles,
    items == null ? null : Object.hashAll(items!),
  );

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

/// The drag was let go over the window: its files are being read, and a
/// [DropDone] with them follows. The drag itself is over.
final class DropRelease extends DropEvent {
  /// Creates the event.
  const DropRelease({super.position});
}

/// A drag was dropped: the files it carried ([files]) and the items that
/// were not local files (links, remote URLs), refused.
final class DropDone extends DropEvent {
  /// Creates the event.
  const DropDone(this.files, {this.refused = 0, super.position});

  /// The local files dropped.
  final List<IntakeFile> files;

  /// How many items were not local files.
  final int refused;
}

/// Whether a drag of [offer] would be taken if it were let go at [position]
/// (global logical coordinates; null when the platform did not tell).
typedef DropAccepts = bool Function(DropOffer offer, Offset? position);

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
  /// [accepts] is asked on every move, for the pointer's shape and for the
  /// drop: where it says no the system shows that nothing is taken, a release
  /// there is no drop, and the drag still goes on. Without it every place
  /// takes.
  Widget wrap(Widget child, {DropAccepts? accepts});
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
      case DropRelease() || DropDone():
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
  const IntakeDrop(this.files, this.position);

  /// The local files taken.
  final List<IntakeFile> files;

  /// Where the drop landed, local to the region; null when the platform
  /// did not tell.
  final Offset? position;

  @override
  String toString() => 'IntakeDrop(${files.length} files at $position)';
}

/// Why a dropped item was not taken.
enum DropRefusal {
  /// It was not a local file (a link, a remote URL, text).
  notAFile,

  /// It was larger than the host's ceiling.
  tooLarge,
}

/// A region of the host's window that takes dropped files: it shows
/// [builder]'s child with whether a drag is over it, and hands the dropped
/// local files to [onDrop].
///
/// Files only: items that are not local files are refused, and so are files
/// over [maxFileBytes]; [onRefused] hears of each. The drag's types are
/// whatever the platform tells; a drag that tells none is offered as
/// unknown files.
///
/// A host with zones in the region says with [accepts] where a drag would be
/// taken, hears of the release at once ([onRelease]) and of the files once
/// they are read ([onDrop]).
class IntakeDropRegion extends StatefulWidget {
  /// Creates the region over [source].
  const IntakeDropRegion({
    required this.source,
    required this.onDrop,
    required this.builder,
    this.accepts,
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

  /// Whether the drag would be taken where it is now; null for everywhere.
  /// The drag stays over the region either way.
  final bool Function(DropHover hover)? accepts;

  /// Called as the drag is let go, before its files are read and before
  /// [builder] is told that no drag is over the region; [onDrop] follows with
  /// what passed.
  final ValueChanged<DropHover>? onRelease;

  /// The largest file taken, in bytes; null for no ceiling.
  final int? maxFileBytes;

  /// Called for each item refused, with why.
  final void Function(DropRefusal reason, IntakeFile? file)? onRefused;

  @override
  State<IntakeDropRegion> createState() => _IntakeDropRegionState();
}

class _IntakeDropRegionState extends State<IntakeDropRegion> {
  late DropTracker _tracker = DropTracker(watchdog: widget.source.watchdog);
  StreamSubscription<DropEvent>? _subscription;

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
    _tracker = DropTracker(watchdog: widget.source.watchdog);
    _subscribe();
  }

  void _subscribe() {
    _subscription = widget.source.events.listen((event) {
      // A source that tells no release lets go as it hands the files over.
      if (event case DropRelease(:final position) || DropDone(:final position)
          when _tracker.active) {
        widget.onRelease?.call(
          DropHover(_tracker.offer!, _local(position ?? _tracker.position)),
        );
      }
      _tracker.add(event);
      if (event is DropDone) _take(event);
    });
  }

  bool _accepts(DropOffer offer, Offset? position) =>
      widget.accepts?.call(DropHover(offer, _local(position))) ?? true;

  void _take(DropDone drop) {
    for (var i = 0; i < drop.refused; i++) {
      widget.onRefused?.call(DropRefusal.notAFile, null);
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
      widget.onDrop(IntakeDrop(taken, _local(drop.position)));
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
      builder: (context, _) => widget.builder(context, switch (_tracker.offer) {
        final offer? => DropHover(offer, _local(_tracker.position)),
        null => null,
      }),
    ),
    accepts: _accepts,
  );
}

/// Reads files and image data from the system clipboard: `super_clipboard`
/// on native platforms, the web's async clipboard, or `FakeClipboardReader`.
abstract interface class ClipboardReader {
  /// The files on the clipboard, and its image data written to local files
  /// (memory on the web); empty when it holds neither.
  Future<List<IntakeFile>> readFiles();
}
