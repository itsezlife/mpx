import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mpx_editor/src/crop/crop.dart';
import 'package:mpx_editor/src/render/canvas/crop_frame_painter.dart';
import 'package:mpx_editor/src/render/canvas/edit_canvas.dart';
import 'package:mpx_editor/src/render/canvas/edit_canvas_controller.dart';
import 'package:mpx_editor/src/render/edit_preview.dart';

/// The crop on its own: the picture, the frame over it, the dim and the grid,
/// worked with fingers, a mouse or a trackpad. Not one button: those are the
/// host's, over the same [controller].
///
/// ```dart
/// Column(
///   children: [
///     Expanded(child: CropView(controller: crop, preview: preview)),
///     TextButton(onPressed: crop.turn, child: const Text('Turn')),
///   ],
/// )
/// ```
///
/// The crop inside the full canvas is an `EditCanvas` with the crop as its
/// tool and a [CropFramePainter] over it, which is what this is.
class CropView extends StatefulWidget {
  /// Shows [controller]'s crop of [preview].
  const CropView({
    required this.controller,
    required this.preview,
    this.padding = const EdgeInsets.all(16),
    this.tokens = const CropFrameTokens(),
    super.key,
  });

  /// The crop. The host's to make and to dispose.
  final CropController controller;

  /// The picture, whole: the crop its recipe may have is not looked at.
  final EditPreview preview;

  /// What the frame keeps free: room for a finger beside its handles, and
  /// what the host's bars cover. The picture may pass under it.
  final EdgeInsets padding;

  /// The look of the frame.
  final CropFrameTokens tokens;

  @override
  State<CropView> createState() => _CropViewState();
}

class _CropViewState extends State<CropView> {
  late final EditCanvasController _canvas = EditCanvasController(
    frame: widget.preview.frame,
    tool: widget.controller,
  );

  // The crop's own motion, while the user's wish for less stands in for it.
  CropMotion? _motion;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isStill = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (isStill == (_motion != null)) return;
    isStill ? _still(widget.controller) : _restoreMotion(widget.controller);
  }

  @override
  void didUpdateWidget(CropView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.controller;
    if (old == widget.controller) return;
    if (_motion != null) {
      _restoreMotion(old);
      _still(widget.controller);
    }
    // Both controllers call listeners that may build.
    scheduleMicrotask(() {
      if (mounted) _canvas.tool = widget.controller;
    });
  }

  void _still(CropController crop) {
    _motion = crop.motion;
    crop.motion = CropMotion.none;
  }

  void _restoreMotion(CropController crop) {
    crop.motion = _motion!;
    _motion = null;
  }

  @override
  void dispose() {
    if (_motion != null) _restoreMotion(widget.controller);
    // After the canvas has left the crop, which it does after the frame.
    scheduleMicrotask(_canvas.dispose);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EditCanvas(
    controller: _canvas,
    preview: widget.preview,
    padding: widget.padding,
    overlay: IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: CropFramePainter(widget.controller, tokens: widget.tokens),
          size: Size.infinite,
        ),
      ),
    ),
  );
}
