import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/color/color_memory.dart';

/// The colours that are one tap away: the presets, and the last ones the user
/// made. One for all tools of the editor.
final class ColorPalette implements ValueListenable<ColorPaletteState> {
  /// Creates the palette. The recent colours start as [recents] and come from
  /// [memory] as soon as it has answered.
  ColorPalette({
    ColorMemory memory = const ColorMemory(null),
    List<EditColor> presets = standardPresets,
    List<EditColor> recents = standardRecents,
  }) : _memory = memory,
       _state = ValueNotifier(
         ColorPaletteState(
           presets: List.unmodifiable(presets),
           recents: List.unmodifiable(recents),
         ),
       ) {
    unawaited(_recall());
  }

  /// The presets of the preset look.
  static const List<EditColor> standardPresets = [
    EditColor(0xFFFF453A),
    EditColor(0xFFFF8A00),
    EditColor(0xFFFFD60A),
    EditColor(0xFF34C759),
    EditColor(0xFF63E6E2),
    EditColor(0xFF0A84FF),
    EditColor(0xFFBF5AF2),
    EditColor(0xFF000000),
    EditColor(0xFFFFFFFF),
  ];

  /// Ten colours for a window, black and white first.
  static const List<EditColor> desktopPresets = [
    EditColor(0xFF000000),
    EditColor(0xFFFFFFFF),
    EditColor(0xFFEA2739),
    EditColor(0xFFFC964D),
    EditColor(0xFFFCDE65),
    EditColor(0xFF80C864),
    EditColor(0xFF49C5ED),
    EditColor(0xFF3051E3),
    EditColor(0xFFDB3AD2),
    EditColor(0xFFFF72A9),
  ];

  /// What the recent colours are before the user made any.
  static const List<EditColor> standardRecents = [
    EditColor(0xFFD7A07C),
    EditColor(0xFF7FAFFE),
    EditColor(0xFFA58FDB),
    EditColor(0xFFDB95AE),
    EditColor(0xFFBADC9F),
  ];

  final ColorMemory _memory;
  final ValueNotifier<ColorPaletteState> _state;
  bool _isDisposed = false;
  bool _isChanged = false;

  @override
  ColorPaletteState get value => _state.value;

  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _state.removeListener(listener);

  /// The user took [color], from the picker or from the picture. One that is
  /// not there yet goes to the front of the recent ones, and the oldest goes;
  /// one that is stays in its place, so that nothing jumps under a finger.
  void take(EditColor color) {
    final ColorPaletteState(:presets, :recents) = value;
    if (presets.contains(color) || recents.contains(color)) return;
    if (recents.isEmpty) return;
    _isChanged = true;
    final next = [color, ...recents.take(recents.length - 1)];
    _publish(next);
    unawaited(_memory.keepRecents(next));
  }

  /// Releases the palette.
  void dispose() {
    _isDisposed = true;
    _state.dispose();
  }

  Future<void> _recall() async {
    final kept = await _memory.recents();
    if (kept == null || _isDisposed || _isChanged) return;
    final recents = value.recents;
    // Another version may have kept more or fewer.
    _publish([...kept, ...recents.skip(kept.length)].take(recents.length));
  }

  void _publish(Iterable<EditColor> recents) =>
      _state.value = ColorPaletteState(
        presets: value.presets,
        recents: List.unmodifiable(recents),
      );
}

/// The colours of a [ColorPalette].
@immutable
final class ColorPaletteState {
  /// Creates the state.
  const ColorPaletteState({required this.presets, required this.recents});

  /// The ones that are always there.
  final List<EditColor> presets;

  /// The last ones the user made, the newest first.
  final List<EditColor> recents;

  /// All of them, in the order they are shown.
  List<EditColor> get colors => [...presets, ...recents];

  @override
  bool operator ==(Object other) =>
      other is ColorPaletteState &&
      listEquals(other.presets, presets) &&
      listEquals(other.recents, recents);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(presets), Object.hashAll(recents));
}
