import 'package:flutter/foundation.dart';

/// Where a file browser stands when the user acts, as far as the answer
/// depends on it.
@immutable
final class FileBrowserState {
  /// Describes a browser; by default at its root, with nothing selected.
  const FileBrowserState({
    this.atRoot = true,
    this.searchOpen = false,
    this.hasSelection = false,
    this.selectMode = false,
    this.singleSelect = false,
    this.transitioning = false,
    this.delivered = false,
  });

  /// Whether the root level shows; false in a folder and in the gallery.
  final bool atRoot;

  /// Whether the search is open.
  final bool searchOpen;

  /// Whether the selection holds anything, picked here or elsewhere.
  final bool hasSelection;

  /// Whether the user entered selecting ([FileBrowserOutcome.startSelecting])
  /// and has not left it.
  final bool selectMode;

  /// Whether the browser was opened for one file.
  final bool singleSelect;

  /// Whether a level change runs.
  final bool transitioning;

  /// Whether the browser has reported its deliver, and the host has not
  /// resumed picking since.
  final bool delivered;

  /// Whether a tap marks files whatever the policy's tap action is: a file
  /// delivered alone would leave the marked ones behind.
  bool get isSelecting => selectMode || hasSelection;
}

/// What the user did in a file browser, or what came back to it.
@immutable
sealed class FileBrowserTrigger {
  const FileBrowserTrigger();

  /// A tap on a file, in a level or among search results.
  const factory FileBrowserTrigger.fileTap({bool selected, bool refused}) =
      FileBrowserTrigger$FileTap;

  /// A long press on a file.
  const factory FileBrowserTrigger.fileLongPress({
    bool selected,
    bool refused,
  }) = FileBrowserTrigger$FileLongPress;

  /// "Select" chosen in the menu a long press offered
  /// ([FileBrowserOutcome.offerSelect]).
  const factory FileBrowserTrigger.selectChosen({bool selected, bool refused}) =
      FileBrowserTrigger$SelectChosen;

  /// A tap on a cell of the gallery level, on its picture or its check.
  const factory FileBrowserTrigger.galleryCellTap({
    bool selected,
    bool refused,
  }) = FileBrowserTrigger$GalleryCellTap;

  /// A tap on a folder, or on a root the browser walks.
  const factory FileBrowserTrigger.folderTap() = FileBrowserTrigger$FolderTap;

  /// A tap on the gallery root.
  const factory FileBrowserTrigger.galleryRootTap() =
      FileBrowserTrigger$GalleryRootTap;

  /// A tap on a root that opens the system file picker.
  const factory FileBrowserTrigger.systemRootTap() =
      FileBrowserTrigger$SystemRootTap;

  /// A long press on a folder, a root or a host's action row.
  const factory FileBrowserTrigger.rowLongPress() =
      FileBrowserTrigger$RowLongPress;

  /// The system file picker returned with files.
  const factory FileBrowserTrigger.systemPickReturned() =
      FileBrowserTrigger$SystemPickReturned;

  /// The last selected file was toggled off.
  const factory FileBrowserTrigger.selectionEmptied() =
      FileBrowserTrigger$SelectionEmptied;

  /// Back: the header's button or the system's.
  const factory FileBrowserTrigger.back() = FileBrowserTrigger$Back;
}

/// A [FileBrowserTrigger] on one file.
sealed class FileBrowserTrigger$OnFile extends FileBrowserTrigger {
  const FileBrowserTrigger$OnFile({
    this.selected = false,
    this.refused = false,
  });

  /// Whether the file is selected now.
  final bool selected;

  /// Whether the filter or the limits refuse the file now.
  final bool refused;

  /// Whether the answer is a refusal. A selected file is never refused: it
  /// is let go, also when the selection is full.
  bool get isRefusal => refused && !selected;
}

/// [FileBrowserTrigger.fileTap].
final class FileBrowserTrigger$FileTap extends FileBrowserTrigger$OnFile {
  /// Creates the trigger.
  const FileBrowserTrigger$FileTap({super.selected, super.refused});
}

/// [FileBrowserTrigger.fileLongPress].
final class FileBrowserTrigger$FileLongPress extends FileBrowserTrigger$OnFile {
  /// Creates the trigger.
  const FileBrowserTrigger$FileLongPress({super.selected, super.refused});
}

/// [FileBrowserTrigger.selectChosen].
final class FileBrowserTrigger$SelectChosen extends FileBrowserTrigger$OnFile {
  /// Creates the trigger.
  const FileBrowserTrigger$SelectChosen({super.selected, super.refused});
}

/// [FileBrowserTrigger.galleryCellTap].
final class FileBrowserTrigger$GalleryCellTap
    extends FileBrowserTrigger$OnFile {
  /// Creates the trigger.
  const FileBrowserTrigger$GalleryCellTap({super.selected, super.refused});
}

/// [FileBrowserTrigger.folderTap].
final class FileBrowserTrigger$FolderTap extends FileBrowserTrigger {
  /// Creates the trigger.
  const FileBrowserTrigger$FolderTap();
}

/// [FileBrowserTrigger.galleryRootTap].
final class FileBrowserTrigger$GalleryRootTap extends FileBrowserTrigger {
  /// Creates the trigger.
  const FileBrowserTrigger$GalleryRootTap();
}

/// [FileBrowserTrigger.systemRootTap].
final class FileBrowserTrigger$SystemRootTap extends FileBrowserTrigger {
  /// Creates the trigger.
  const FileBrowserTrigger$SystemRootTap();
}

/// [FileBrowserTrigger.rowLongPress].
final class FileBrowserTrigger$RowLongPress extends FileBrowserTrigger {
  /// Creates the trigger.
  const FileBrowserTrigger$RowLongPress();
}

/// [FileBrowserTrigger.systemPickReturned].
final class FileBrowserTrigger$SystemPickReturned extends FileBrowserTrigger {
  /// Creates the trigger.
  const FileBrowserTrigger$SystemPickReturned();
}

/// [FileBrowserTrigger.selectionEmptied].
final class FileBrowserTrigger$SelectionEmptied extends FileBrowserTrigger {
  /// Creates the trigger.
  const FileBrowserTrigger$SelectionEmptied();
}

/// [FileBrowserTrigger.back].
final class FileBrowserTrigger$Back extends FileBrowserTrigger {
  /// Creates the trigger.
  const FileBrowserTrigger$Back();
}

/// What a file browser does about a [FileBrowserTrigger].
enum FileBrowserOutcome {
  /// Nothing: the trigger has no meaning here, or a guard holds it. A held
  /// back is still the browser's: it goes no further.
  nothing,

  /// Toggle the file in the selection.
  toggle,

  /// Report the pick to the host as finished; once, until the host
  /// resumes picking.
  deliver,

  /// Offer "Select" for the file, in a menu the host shows.
  offerSelect,

  /// Enter selecting with the file selected.
  startSelecting,

  /// Leave selecting.
  stopSelecting,

  /// Enter the folder's or the root's level.
  enterLevel,

  /// Enter the gallery level.
  enterGallery,

  /// Open the system file picker.
  openSystemPicker,

  /// Add the picked files to the selection, each through its gate.
  join,

  /// Report the refusal, with its reason, to the host; nothing changes.
  refuse,

  /// Close the search.
  closeSearch,

  /// Go back one level.
  leaveLevel,

  /// Leave back to the host: the browser has nothing to undo.
  hostBack,
}
