import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/files/file_browser_controller.dart';
import 'package:mpx_ui/src/files/file_browser_taps.dart';
import 'package:mpx_ui/src/files/file_pick.dart';
import 'package:mpx_ui/src/library/picker_selection.dart';

/// A file browser's selection as the library grid sees it: a cell shows
/// what the browser has selected, and a toggle is the browser's own tap on
/// an item ([FileBrowserController.tapAsset]), so an item joins the files
/// as a [FilePick.asset] under the same guards and gate.
///
/// A refusal is told to the host once, by the browser, with its own
/// [FileRefusal]; the [PickerRefusal] answered here is for the grid alone.
/// A toggle the browser does not take for one (a level change runs, the item
/// was delivered) changes nothing and answers how the item stands.
///
/// For a host that draws the gallery level with a grid of its own;
/// `FileGalleryLevel` has one.
final class FileGallerySelection implements PickerSelection {
  /// Joins [controller]'s selection to a grid whose items [assetOf] knows.
  const FileGallerySelection(this.controller, {required this.assetOf});

  /// The browser.
  final FileBrowserController controller;

  /// The item of an id among those the grid has read, or null.
  final LibraryAsset? Function(LibraryAssetId id) assetOf;

  /// The selected library items, in order; the files between them have no
  /// key here.
  @override
  List<MediaKey> get keys => [
    for (final pick in controller.selection.picks)
      if (pick case FilePick$Asset(:final asset))
        LibraryKeys.libraryKeyOf(asset),
  ];

  /// The 1-based place of [key] among everything picked, files included
  /// ([FileBrowserSelection.orderOf]).
  @override
  int? orderOf(MediaKey key) => switch (_selected(key)) {
    final pick? => controller.selection.orderOf(pick),
    null => null,
  };

  @override
  PickerRefusal? refusalOf(MediaKey key) {
    final pick = _pickOf(key);
    if (pick == null) return PickerRefusal.other;
    return switch (controller.refusalOf(pick)) {
      final reason? => _refusal(reason),
      null => null,
    };
  }

  @override
  PickerToggle toggle(MediaKey key) {
    final pick = _pickOf(key);
    if (pick == null) return const PickerToggle$Refused(PickerRefusal.other);
    // Asked first: afterwards the browser may already have moved on.
    final refusal = controller.refusalOf(pick);
    final outcome = controller.tapAsset(pick.asset);
    if (outcome == FileBrowserOutcome.refuse) {
      return PickerToggle$Refused(switch (refusal) {
        final reason? => _refusal(reason),
        // The selection refused what it had not said it would.
        null => PickerRefusal.other,
      });
    }
    return switch (orderOf(key)) {
      final order? => PickerToggle$Selected(order),
      null => const PickerToggle$Deselected(),
    };
  }

  @override
  List<(MediaKey, PickerRefusal)> toggleRange(List<MediaKey> keys, {bool? to}) {
    if (keys.isEmpty) return const [];
    final selecting = to ?? _selected(keys.first) == null;
    return [
      for (final key in keys)
        if ((_selected(key) != null) != selecting)
          if (toggle(key) case PickerToggle$Refused(:final reason))
            (key, reason),
    ];
  }

  /// Lets [keys] go because the library lost them. Not a tap: it happens
  /// whatever the browser is doing.
  void drop(Iterable<MediaKey> keys) => keys
      .map(_selected)
      .nonNulls
      .toList()
      .forEach(controller.selection.toggle);

  @override
  void addListener(VoidCallback listener) =>
      controller.selection.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      controller.selection.removeListener(listener);

  // A pick is told apart by its id alone, so an item the grid has not read
  // (picked in another album) is found among the picks.
  FilePick$Asset? _pickOf(MediaKey key) {
    final target = LibraryKeys.read(key);
    if (target == null || target.isThumbnail) return null;
    return switch (assetOf(target.asset)) {
      final asset? => FilePick$Asset(asset),
      null =>
        controller.selection.picks
            .whereType<FilePick$Asset>()
            .where((pick) => pick.asset.id == target.asset)
            .firstOrNull,
    };
  }

  FilePick$Asset? _selected(MediaKey key) => switch (_pickOf(key)) {
    final pick? when controller.isSelected(pick) => pick,
    _ => null,
  };

  static PickerRefusal _refusal(FileRefusal reason) => switch (reason) {
    FileRefusal$Cap() => PickerRefusal.cap,
    FileRefusal$Filtered() => PickerRefusal.kind,
    FileRefusal$Unreadable() ||
    FileRefusal$Empty() ||
    FileRefusal$TooLarge() ||
    FileRefusal$Host() => PickerRefusal.other,
  };
}
