import 'package:flutter/foundation.dart';
import 'package:mpx_ui/src/files/file_pick.dart';

/// What a [FileBrowserSelection.toggle] did.
@immutable
sealed class FileToggle {
  const FileToggle();

  /// The pick joined the selection.
  const factory FileToggle.selected() = FileToggle$Selected;

  /// The pick left the selection.
  const factory FileToggle.deselected() = FileToggle$Deselected;

  /// The pick was refused for [reason]; nothing changed.
  const factory FileToggle.refused(FileRefusal reason) = FileToggle$Refused;
}

/// [FileToggle.selected].
final class FileToggle$Selected extends FileToggle {
  /// Creates the result.
  const FileToggle$Selected();
}

/// [FileToggle.deselected].
final class FileToggle$Deselected extends FileToggle {
  /// Creates the result.
  const FileToggle$Deselected();
}

/// [FileToggle.refused].
final class FileToggle$Refused extends FileToggle {
  /// Creates the result.
  const FileToggle$Refused(this.reason);

  /// Why.
  final FileRefusal reason;
}

/// What the user picked in a file browser: the seam to a host's own
/// selection, which may hold more than files. A simple host takes
/// [OrderedFileSelection]. All meet `FileBrowserSelectionContract`.
///
/// ## Contract
///
/// - [picks] are in the order they were picked, each once.
/// - [isEmpty] is false whenever the selection holds anything, also what
///   [picks] cannot name (picked elsewhere): a tap then marks a file
///   instead of delivering it alone.
/// - [orderOf] counts everything selected, so that an order number is the
///   same wherever the pick is shown: a selection that holds more than
///   [picks] names counts that too, and never makes up a pick for it.
/// - [refusalOf] answers why selecting a pick would be refused now, and null
///   for one that would be taken or is selected.
/// - [toggle] lets a selected pick go, always; a refused one changes
///   nothing. The browser reports the refusal to the host, so an
///   implementation reports none itself.
/// - Listeners are notified after every change, whoever made it.
abstract interface class FileBrowserSelection implements Listenable {
  /// The picks, in order.
  List<FilePick> get picks;

  /// Whether nothing is selected.
  bool get isEmpty;

  /// Whether [pick] is selected.
  bool contains(FilePick pick);

  /// The 1-based place of [pick] among everything selected, or null when it
  /// is not selected.
  int? orderOf(FilePick pick);

  /// Why selecting [pick] would be refused now, or null. A reason of the
  /// host's own is a [FileRefusal.host].
  FileRefusal? refusalOf(FilePick pick);

  /// Selects [pick] when it is not selected, lets it go when it is.
  FileToggle toggle(FilePick pick);
}

/// A host's check of a pick before it is selected: null takes it, and a
/// [FileRefusal.host] refuses it for the host's own reason.
typedef FileGate = FileRefusal? Function(FilePick pick);

/// The default [FileBrowserSelection]: in the order picked, with the host's
/// [gate], a largest size and a cap.
final class OrderedFileSelection extends ChangeNotifier
    implements FileBrowserSelection {
  /// Creates an empty selection.
  OrderedFileSelection({this.gate, this.maxBytes, this.cap})
    : assert(maxBytes == null || maxBytes > 0, 'A size limit is positive.'),
      assert(cap == null || cap > 0, 'A cap is positive.');

  /// The host's check, run before the others.
  final FileGate? gate;

  /// The most bytes a file may have; null for no limit. A pick whose size is
  /// not known passes.
  final int? maxBytes;

  /// The most picks it holds; null for no limit.
  final int? cap;

  // Insertion order is the order picked.
  final Set<FilePick> _picks = {};

  @override
  List<FilePick> get picks => List.unmodifiable(_picks);

  @override
  bool get isEmpty => _picks.isEmpty;

  @override
  bool contains(FilePick pick) => _picks.contains(pick);

  @override
  int? orderOf(FilePick pick) =>
      switch (_picks.toList(growable: false).indexOf(pick)) {
        -1 => null,
        final index => index + 1,
      };

  @override
  FileRefusal? refusalOf(FilePick pick) {
    if (_picks.contains(pick)) return null;
    if (gate?.call(pick) case final refused?) return refused;
    final size = pick.size;
    if (size == 0) return const FileRefusal.empty();
    if ((size, maxBytes) case (final size?, final most?) when size > most) {
      return const FileRefusal.tooLarge();
    }
    if (cap case final cap? when _picks.length >= cap) {
      return const FileRefusal.cap();
    }
    return null;
  }

  @override
  FileToggle toggle(FilePick pick) {
    if (_picks.remove(pick)) {
      notifyListeners();
      return const FileToggle.deselected();
    }
    if (refusalOf(pick) case final reason?) return FileToggle.refused(reason);
    _picks.add(pick);
    notifyListeners();
    return const FileToggle.selected();
  }

  /// Lets everything go.
  void clear() {
    if (_picks.isEmpty) return;
    _picks.clear();
    notifyListeners();
  }
}
