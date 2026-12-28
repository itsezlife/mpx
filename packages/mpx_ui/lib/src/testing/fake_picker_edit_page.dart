import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_ui/src/library/picker_editor.dart';

/// A [PickerEditPage] that shows nothing and records what an editor asks of
/// it. Everything it is asked for is ready at once.
final class FakePickerEditPage implements PickerEditPage {
  /// Whether [hold] is granted.
  bool canBeHeld = true;

  /// What the last [hold] gave to be called instead of leaving.
  VoidCallback? onBack;

  /// How often it was held.
  int holds = 0;

  /// How often it was let go.
  int releases = 0;

  /// What [prepare] was asked for, in order.
  final List<(MediaKey, EditedPicture?)> prepared = [];

  /// Whether it is held now.
  bool get isHeld => holds > releases;

  @override
  bool hold(VoidCallback onBack) {
    if (!canBeHeld) return false;
    this.onBack = onBack;
    holds++;
    return true;
  }

  @override
  void release() => releases++;

  @override
  Future<void> whenAtRest() async {}

  @override
  Future<void> prepare(MediaKey key, EditedPicture? picture) async =>
      prepared.add((key, picture));
}
