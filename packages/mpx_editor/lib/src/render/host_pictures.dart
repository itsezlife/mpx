import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/host_picture.dart';
import 'package:mpx_editor/src/render/preview_motion.dart';
import 'package:mpx_editor/src/render/render_content.dart';

/// The host's pictures in one render, each asked for once and kept as long as
/// it: a deleted one too, so that an undo shows it at once.
///
/// A preview shares its own with the field over it. A text goes from the one
/// to the other when an edit begins and ends, and its pictures are there and
/// at the moment they were at.
final class HostPictures {
  /// Creates the pictures of [content], none longer than [maxSide] pixels.
  /// What moves plays with [motion], and is its first frame without.
  HostPictures(this._content, {required this.maxSide, this.motion});

  final RenderContent _content;

  /// The longest side a picture is asked for.
  final int maxSide;

  /// What plays them; null where one moment is drawn.
  final PreviewMotion? motion;

  final Map<HostContentKey, HostPictureShown> _held = {};
  final Map<HostContentKey, Future<void>> _asked = {};
  bool _isDisposed = false;

  /// The picture of [key], once it is loaded.
  HostPictureShown? operator [](HostContentKey key) => _held[key];

  /// Asks for those of [keys] that are not here; null when all are. It waits
  /// for all, also when one fails, and then fails with that.
  Future<void>? load(Iterable<HostContentKey> keys) {
    final pending = [
      for (final key in {...keys})
        if (!_held.containsKey(key)) _asked[key] ??= _load(key),
    ];
    return pending.isEmpty ? null : Future.wait(pending);
  }

  Future<void> _load(HostContentKey key) async {
    try {
      final picture = await _ask(key);
      if (_isDisposed) return picture.dispose();
      _held[key] = picture;
    } finally {
      // One that failed is asked for again.
      unawaited(_asked.remove(key));
    }
  }

  Future<HostPictureShown> _ask(HostContentKey key) async {
    final motion = this.motion;
    if (motion == null) {
      return HostPictureShown._(await _content.loadEntityStill(key, maxSide));
    }
    switch (await _content.loadEntity(key, maxSide)) {
      case HostPicture$Still(:final image):
        return HostPictureShown._(image);
      case final HostPicture$Animated picture:
        try {
          final first = await _content.frameOf(
            picture,
            Duration.zero,
            math.min(maxSide, PreviewMotion.maxSide),
          );
          return HostPictureShown._(first, moving: motion.play(picture, first));
        } on Object {
          picture.dispose();
          rethrow;
        }
    }
  }

  /// Draws [image] into the middle of [box] in its own shape: the host's
  /// picture may differ from what it said by a rounding, or more.
  static void paint(ui.Canvas canvas, ui.Image image, ui.Rect box) {
    final factor = math.min(box.width / image.width, box.height / image.height);
    canvas.drawImageRect(
      image,
      ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      ui.Rect.fromCenter(
        center: box.center,
        width: image.width * factor,
        height: image.height * factor,
      ),
      ui.Paint()
        ..filterQuality = ui.FilterQuality.medium
        ..isAntiAlias = true,
    );
  }

  /// Lets go of all of them; one still on its way when it comes.
  void dispose() {
    _isDisposed = true;
    for (final picture in _held.values) {
      picture.dispose();
    }
    _held.clear();
  }
}

/// What is shown of one of the [HostPictures]: an image, or what plays, whose
/// first frame it is.
final class HostPictureShown {
  const HostPictureShown._(this.image, {this.moving});

  /// The image.
  final ui.Image image;

  /// What plays; null for a still.
  final MovingPicture? moving;

  /// Lets go of it.
  void dispose() {
    if (moving case final moving?) return moving.dispose();
    image.dispose();
  }
}
