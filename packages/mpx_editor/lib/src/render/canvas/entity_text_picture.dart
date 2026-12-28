import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/host_pictures.dart';

/// A host's picture among the letters of a field. Its place stays empty until
/// the picture is there, or when the host has none, which the render is to
/// report.
class EntityTextPicture extends StatefulWidget {
  /// Shows [content] of [pictures] in a square of [side].
  const EntityTextPicture({
    required this.content,
    required this.pictures,
    required this.side,
    required this.scale,
    super.key,
  });

  /// The host's name for it.
  final HostContentKey content;

  /// Where it is.
  final HostPictures? pictures;

  /// Its height and width in the field.
  final double side;

  /// Logical pixels to a unit of the field, for frames no larger than they
  /// are seen.
  final double scale;

  @override
  State<EntityTextPicture> createState() => _EntityTextPictureState();
}

class _EntityTextPictureState extends State<EntityTextPicture> {
  HostPictureShown? _shown;

  @override
  void initState() {
    super.initState();
    _take();
  }

  @override
  void didUpdateWidget(EntityTextPicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.content != widget.content ||
        oldWidget.pictures != widget.pictures) {
      oldWidget.pictures?.motion?.leave(this);
      _shown = null;
      _take();
    } else {
      _join();
    }
  }

  @override
  void dispose() {
    widget.pictures?.motion?.leave(this);
    super.dispose();
  }

  void _take() {
    final pictures = widget.pictures;
    if (pictures == null) return;
    final pending = pictures.load([widget.content]);
    if (pending != null) unawaited(_wait(pending, pictures));
    _shown = pictures[widget.content];
    _join();
  }

  Future<void> _wait(Future<void> pending, HostPictures pictures) async {
    try {
      await pending;
    } on Object {
      return;
    }
    if (!mounted || pictures != widget.pictures) return;
    setState(() => _shown = pictures[widget.content]);
    _join();
  }

  void _join() {
    if (_shown?.moving case final moving?) {
      widget.pictures!.motion!.join(this, moving, widget.side * widget.scale);
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: widget.side,
    child: switch (_shown) {
      null => null,
      final shown => RepaintBoundary(
        child: CustomPaint(painter: _Painter(widget.pictures!, shown)),
      ),
    },
  );
}

class _Painter extends CustomPainter {
  _Painter(this.pictures, this.shown)
    : super(repaint: shown.moving == null ? null : pictures.motion);

  final HostPictures pictures;
  final HostPictureShown shown;

  @override
  void paint(Canvas canvas, Size size) {
    final image = switch ((shown.moving, pictures.motion)) {
      (final moving?, final motion?) => motion.shownOf(moving),
      _ => shown.image,
    };
    HostPictures.paint(canvas, image, Offset.zero & size);
  }

  @override
  bool shouldRepaint(_Painter oldDelegate) => oldDelegate.shown != shown;
}
