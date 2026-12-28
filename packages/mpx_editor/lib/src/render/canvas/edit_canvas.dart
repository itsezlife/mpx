import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/color/color_samples.dart';
import 'package:mpx_editor/src/crop/crop.dart';
import 'package:mpx_editor/src/render/canvas/canvas_recognizer.dart';
import 'package:mpx_editor/src/render/canvas/edit_canvas_controller.dart';
import 'package:mpx_editor/src/render/canvas/video_layer.dart';
import 'package:mpx_editor/src/render/edit_preview.dart';
import 'package:mpx_editor/src/render/preview_motion.dart';

/// The canvas: shows a [preview] and feeds fingers, a mouse and a trackpad to
/// its [controller], which gives them to the active tool or zooms.
///
/// It fills its place and paints nothing behind the picture.
class EditCanvas extends StatefulWidget {
  /// Shows [preview].
  const EditCanvas({
    required this.controller,
    required this.preview,
    this.padding = EdgeInsets.zero,
    this.clip,
    this.overlay,
    this.excerpt,
    this.still,
    this.excerptIn,
    super.key,
  });

  /// Where the picture lies and which tool works on it. The host's to make
  /// and to dispose; it follows the frame of [preview].
  final EditCanvasController controller;

  /// The picture.
  final EditPreview preview;

  /// What the host's bars cover: the picture lies whole in what is left, and
  /// passes under them when zoomed.
  final EdgeInsets padding;

  /// The shape the output is cut to, when it is cut.
  final OutputClip? clip;

  /// What the active tool shows over the picture, over the whole canvas and
  /// in its coordinates. Where it takes pointers the canvas gets none, so put
  /// what is only painted under an [IgnorePointer].
  final Widget? overlay;

  /// The finished result of a video as another surface shows it, laid where
  /// the picture lies: over it, or beneath, where its frames come all the
  /// same. While a tool places the whole picture itself, only with
  /// [excerptIn].
  final (VideoSurface surface, {bool isShown})? excerpt;

  /// A frame of it that stands in for the [excerpt] until that is shown,
  /// placed as it is.
  final (VideoSurface surface, {bool isShown})? still;

  /// The crop, whose frame is the place of the [excerpt] while it places the
  /// picture; null for none there.
  final ValueListenable<CropScene?>? excerptIn;

  /// The canvas's pixels as [controller] shows [preview] now, for an
  /// `Eyedropper` laid over it: the picture with every edit, over black. Not
  /// for a video, whose moving picture is not read.
  /// [pixelRatio] is how many there are to a logical pixel; null while the
  /// canvas is not laid out.
  static Future<ColorSamples?> samplesOf({
    required EditCanvasController controller,
    required EditPreview preview,
    EdgeInsets padding = EdgeInsets.zero,
    OutputClip? clip,
    double pixelRatio = 1,
  }) async {
    final size = controller.view.value?.size;
    if (size == null || size.isEmpty) return null;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(pixelRatio)
      ..drawColor(const Color(0xFF000000), BlendMode.src);
    _PicturePainter(
      controller: controller,
      preview: preview,
      padding: padding,
      clip: clip,
    ).paint(canvas, size);
    final picture = recorder.endRecording();
    ui.Image? image;
    try {
      image = picture.toImageSync(
        (size.width * pixelRatio).ceil(),
        (size.height * pixelRatio).ceil(),
      );
      return await ColorSamples.read(image);
    } finally {
      picture.dispose();
      image?.dispose();
    }
  }

  @override
  State<EditCanvas> createState() => _EditCanvasState();
}

class _EditCanvasState extends State<EditCanvas>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onFrame);
  Duration _lastFrame = Duration.zero;
  MouseCursor _cursor = MouseCursor.defer;

  // Which of two canvases shows a controller, while a layout moves it from one
  // place of the tree to another: the one that goes must not end the other.
  static final Expando<_EditCanvasState> _shownBy = Expando();

  // The place the controller is told after the frame it was laid out in: it
  // calls listeners that may build.
  Size? _size;
  bool _isTelling = false;

  EditCanvasController get _canvas => widget.controller;
  PreviewMotion get _motion => widget.preview.motion;

  @override
  void initState() {
    super.initState();
    widget.preview.addListener(_followPreview);
    _motion.needsFrames.addListener(_updateTicker);
    _canvas.needsFrames.addListener(_updateTicker);
    // Nobody listens to a canvas that is not laid out yet.
    if (_canvas.view.value == null) _followPreview();
  }

  @override
  void didUpdateWidget(EditCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.preview != widget.preview) {
      oldWidget.preview.removeListener(_followPreview);
      oldWidget.preview.motion.needsFrames.removeListener(_updateTicker);
      widget.preview.addListener(_followPreview);
      _motion.needsFrames.addListener(_updateTicker);
      _readMedia();
    }
    if (oldWidget.controller != widget.controller) {
      final old = oldWidget.controller;
      old.needsFrames.removeListener(_updateTicker);
      _leave(old);
      _canvas.needsFrames.addListener(_updateTicker);
    }
    _tell();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _readMedia();
  }

  void _readMedia() {
    final reducesMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _canvas.reducesMotion = reducesMotion;
    _motion
      ..reducesMotion = reducesMotion
      ..pixelRatio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
  }

  @override
  void dispose() {
    widget.preview.removeListener(_followPreview);
    _motion.needsFrames.removeListener(_updateTicker);
    _canvas.needsFrames.removeListener(_updateTicker);
    _ticker.dispose();
    _leave(_canvas);
    super.dispose();
  }

  // After the build: the tool ends what is going on, and calls its listeners.
  void _leave(EditCanvasController canvas) => scheduleMicrotask(() {
    if (identical(_shownBy[canvas], this)) canvas.layout(null);
  });

  void _followPreview() => _canvas.frame = widget.preview.frame;

  void _tell() {
    if (_isTelling) return;
    _isTelling = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _isTelling = false;
      if (!mounted) return;
      _shownBy[_canvas] = this;
      _followPreview();
      _canvas.layout(_size, padding: widget.padding);
      _updateTicker();
    });
  }

  // One ticker for a fling and for what plays.
  void _updateTicker() {
    final isNeeded = _canvas.needsFrames.value || _motion.needsFrames.value;
    if (isNeeded == _ticker.isActive) return;
    if (_ticker.isActive) {
      _ticker.stop();
    } else {
      _lastFrame = Duration.zero;
      unawaited(_ticker.start());
    }
  }

  void _onFrame(Duration elapsed) {
    final passed = elapsed - _lastFrame;
    _lastFrame = elapsed;
    if (_canvas.needsFrames.value) _canvas.advance(passed);
    _motion.advance(passed);
  }

  void _hover(PointerEvent? event) {
    if (!mounted) return;
    final cursor = _canvas.hover(
      event == null ? null : CanvasRecognizer.pointerOf(event),
    );
    if (cursor != _cursor) setState(() => _cursor = cursor);
  }

  // Nothing hovers while a button is down: what is held stays held until then.
  void _hold(PointerDownEvent event) {
    final isPan = event.buttons == kMiddleMouseButton;
    if (!isPan && _cursor != SystemMouseCursors.grab) return;
    setState(() => _cursor = SystemMouseCursors.grabbing);
  }

  void _letGo(PointerEvent event) {
    if (_cursor == SystemMouseCursors.grabbing) _hover(event);
  }

  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent && event is! PointerScaleEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (event) => switch (event) {
        PointerScrollEvent(:final localPosition, :final scrollDelta) =>
          _canvas.scroll(localPosition, scrollDelta),
        // A trackpad's pinch, in a browser.
        PointerScaleEvent(:final localPosition, :final scale) =>
          _canvas.scaleBy(localPosition, scale),
        _ => false,
      },
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      List<Widget> layers({required bool isShown}) => [
        for (final layer in [widget.excerpt, widget.still])
          if (layer case (
            final surface,
            isShown: final isOver,
          ) when isOver == isShown)
            ExcerptLayer(
              key: ObjectKey(surface),
              controller: _canvas,
              surface: surface,
              padding: widget.padding,
              crop: widget.excerptIn,
            ),
      ];
      if (size != _size) {
        _size = size;
        _tell();
      }
      return Stack(
        alignment: Alignment.topLeft,
        fit: StackFit.expand,
        children: [
          ...layers(isShown: false),
          Listener(
            key: const ValueKey('picture'),
            onPointerSignal: _onSignal,
            onPointerDown: _hold,
            onPointerUp: _letGo,
            onPointerCancel: _letGo,
            child: MouseRegion(
              cursor: _cursor,
              onHover: _hover,
              onExit: (_) => _hover(null),
              child: RawGestureDetector(
                behavior: HitTestBehavior.opaque,
                gestures: {
                  CanvasRecognizer:
                      GestureRecognizerFactoryWithHandlers<CanvasRecognizer>(
                        () =>
                            CanvasRecognizer(canvas: _canvas, debugOwner: this),
                        (recognizer) => recognizer.canvas = _canvas,
                      ),
                },
                child: RepaintBoundary(
                  child: CustomPaint(
                    foregroundPainter: _PicturePainter(
                      controller: _canvas,
                      preview: widget.preview,
                      padding: widget.padding,
                      clip: widget.clip,
                    ),
                    size: Size.infinite,
                    child: switch (widget.preview) {
                      EditPreview$Photo() => null,
                      final EditPreview$Video preview => VideoLayer(
                        controller: _canvas,
                        preview: preview,
                        padding: widget.padding,
                        clip: widget.clip,
                      ),
                    },
                  ),
                ),
              ),
            ),
          ),
          ...layers(isShown: true),
          ?widget.overlay,
        ],
      );
    },
  );
}

class _PicturePainter extends CustomPainter {
  _PicturePainter({
    required this.controller,
    required this.preview,
    required this.padding,
    required this.clip,
  }) : super(
         repaint: Listenable.merge([
           preview,
           preview.motion,
           controller.view,
           controller.placement,
         ]),
       );

  final EditCanvasController controller;
  final EditPreview preview;
  final EdgeInsets padding;
  final OutputClip? clip;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    if (controller.placement.value case final placement?) {
      canvas.transform(placement);
      preview.paintSource(canvas);
    } else if (controller.viewOn(size, padding: padding) case final view?) {
      canvas.translate(view.result.left, view.result.top);
      preview.paint(canvas, view.result.size, clip: clip);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PicturePainter oldDelegate) =>
      oldDelegate.controller != controller ||
      oldDelegate.preview != preview ||
      oldDelegate.padding != padding ||
      oldDelegate.clip != clip;
}
