import 'dart:async';
import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart' show FrameLoop, MediaDimensions;
import 'package:mpx_editor/src/render/render.dart';

/// A host's animated picture whose every frame says which it is: a flat colour
/// whose red is the number of the frame.
///
/// [asked] has every frame it was asked for. Set [hold] to answer when the
/// test says ([release]), and [failure] to fail.
final class FakeMovingContent {
  /// Creates the content.
  FakeMovingContent({
    this.duration = const Duration(seconds: 1),
    this.frameRate = 30,
    this.shape = 1,
    this.paint,
  });

  /// How long it is.
  final Duration duration;

  /// Its frames a second.
  final int frameRate;

  /// Its width to its height. The longer side is what was asked for.
  final double shape;

  /// Draws frame `index` over the flat colour; null for the colour alone.
  final void Function(ui.Canvas canvas, ui.Size size, int index)? paint;

  /// The time and the longest side of every frame asked for, in order.
  final List<(Duration time, int maxSide)> asked = [];

  /// Fails every frame with this while it is set.
  Object? failure;

  /// Whether frames wait for [release].
  bool hold = false;

  /// How many pictures are with a receiver.
  int get open => _open;
  int _open = 0;

  /// How many frames are being waited for.
  int get waiting => _waiting;
  int _waiting = 0;

  final List<Completer<void>> _held = [];

  /// The picture, a new one each time.
  HostPicture picture() {
    _open++;
    return HostPicture.animated(
      duration: duration,
      frameRate: frameRate.toDouble(),
      frameAt: _frameAt,
      onDispose: () => _open--,
    );
  }

  /// Answers every frame that waits.
  void release() {
    for (final held in _held) {
      held.complete();
    }
    _held.clear();
  }

  Future<ui.Image> _frameAt(Duration time, int maxSide) async {
    asked.add((time, maxSide));
    _waiting++;
    try {
      if (hold) {
        final held = Completer<void>();
        _held.add(held);
        await held.future;
      }
      if (failure case final failure?) {
        Error.throwWithStackTrace(failure, StackTrace.current);
      }
      return _draw(time, maxSide);
    } finally {
      _waiting--;
    }
  }

  ui.Image _draw(Duration time, int maxSide) {
    final size = shape >= 1
        ? ui.Size(maxSide.toDouble(), maxSide / shape)
        : ui.Size(maxSide * shape, maxSide.toDouble());
    final index = FrameLoop(
      size: const MediaDimensions(1, 1),
      period: duration,
      frameRate: frameRate,
    ).frameAt(time);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..drawColor(ui.Color.fromARGB(255, index, 0, 128), ui.BlendMode.src);
    paint?.call(canvas, size, index);
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(size.width.round(), size.height.round());
    } finally {
      picture.dispose();
    }
  }
}
