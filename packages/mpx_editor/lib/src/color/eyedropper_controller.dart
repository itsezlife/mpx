import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/color/color_samples.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';

/// How the eyedropper's loupe follows a finger.
enum EyedropperManner {
  /// It is where the finger is.
  underFinger,

  /// It goes as far as the finger does, from where it stands: the finger does
  /// not cover it.
  besideFinger;

  /// The preset for [environment]; a mouse covers nothing.
  static EyedropperManner forEnvironment(EditEnvironment environment) =>
      environment.platform == EditPlatform.iOS ? besideFinger : underFinger;
}

/// Taking a colour from the picture, without a widget: the loupe follows one
/// pointer, and the colour in its middle is taken when the pointer lifts.
///
/// Whatever comes after that, or beside that pointer, does nothing.
final class EyedropperController implements ValueListenable<EyedropperState> {
  /// Starts in the middle of [size], which [samples] covers. [onDone] is
  /// called once, with the colour, or null when the pointer was taken away.
  EyedropperController({
    required this.samples,
    required this.size,
    required this.onDone,
    this.manner = EyedropperManner.underFinger,
  }) : assert(!size.isEmpty, 'There is something to look at') {
    _state = ValueNotifier(_at(size.center(Offset.zero)));
  }

  /// What is read.
  final ColorSamples samples;

  /// The place it is shown in, in logical pixels.
  final Size size;

  /// How the loupe follows a finger.
  final EyedropperManner manner;

  /// Gets the colour.
  final ValueChanged<EditColor?> onDone;

  late final ValueNotifier<EyedropperState> _state;
  int? _pointer;
  // From the pointer to the middle of the loupe.
  Offset _off = Offset.zero;
  bool _isDone = false;

  @override
  EyedropperState get value => _state.value;

  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _state.removeListener(listener);

  /// Releases the controller.
  void dispose() => _state.dispose();

  /// [pointer] came down at [position]; [kind] says with what. A mouse always
  /// has the loupe under it.
  void pointerDown(
    int pointer,
    Offset position, {
    PointerDeviceKind kind = PointerDeviceKind.touch,
  }) {
    if (_isDone || _pointer != null) return;
    _pointer = pointer;
    _off =
        manner == EyedropperManner.besideFinger &&
            kind == PointerDeviceKind.touch
        ? value.position - position
        : Offset.zero;
    _state.value = _at(position + _off);
  }

  /// [pointer] moved to [position].
  void pointerMove(int pointer, Offset position) {
    if (_isDone || pointer != _pointer) return;
    _state.value = _at(position + _off);
  }

  /// A mouse is at [position] with no button down.
  void hover(Offset position) {
    if (_isDone || _pointer != null) return;
    _state.value = _at(position);
  }

  /// [pointer] went up: its colour is taken.
  void pointerUp(int pointer) {
    if (pointer == _pointer) _finish(value.color);
  }

  /// [pointer] was taken away: no colour is.
  void pointerCancel(int pointer) {
    if (pointer == _pointer) cancel();
  }

  /// Ends it without a colour.
  void cancel() => _finish(null);

  void _finish(EditColor? color) {
    if (_isDone) return;
    _isDone = true;
    onDone(color);
  }

  EyedropperState _at(Offset wanted) {
    if (!wanted.isFinite) return value;
    final position = Offset(
      wanted.dx.clamp(0, size.width),
      wanted.dy.clamp(0, size.height),
    );
    final x = _pixel(position.dx / size.width, samples.width);
    final y = _pixel(position.dy / size.height, samples.height);
    return EyedropperState(
      position: position,
      x: x,
      y: y,
      color: samples.at(x, y),
    );
  }

  static int _pixel(double part, int count) =>
      math.min((part * count).floor(), count - 1);
}

/// What an [EyedropperController] is at.
@immutable
final class EyedropperState {
  /// Creates the state.
  const EyedropperState({
    required this.position,
    required this.x,
    required this.y,
    required this.color,
  });

  /// The middle of the loupe.
  final Offset position;

  /// The pixel in its middle, from the left.
  final int x;

  /// The pixel in its middle, from the top.
  final int y;

  /// That pixel's colour.
  final EditColor color;

  @override
  bool operator ==(Object other) =>
      other is EyedropperState &&
      other.position == position &&
      other.x == x &&
      other.y == y &&
      other.color == color;

  @override
  int get hashCode => Object.hash(position, x, y, color);
}
