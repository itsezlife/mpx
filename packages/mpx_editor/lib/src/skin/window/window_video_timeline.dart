import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/crop/crop.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_labels.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/video/video_timeline.dart';
import 'package:mpx_editor/src/skin/video/video_track_view.dart';
import 'package:mpx_editor/src/skin/window/window_video_picture.dart';
import 'package:mpx_editor/src/skin/window/window_video_tokens.dart';
import 'package:mpx_editor/src/video/video.dart';

/// The timeline of a video in a window: the times of what is kept over its
/// middle, the size beside them, and the cover over the play handle
/// ([VideoCoverMotion]), whose bubble and flight are painted above it, over the
/// picture.
class EditorWindowVideoTimeline extends StatefulWidget {
  /// The timeline of [surface].
  const EditorWindowVideoTimeline({
    required this.surface,
    required this.look,
    super.key,
  });

  /// The surface; its session edits a video.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  @override
  State<EditorWindowVideoTimeline> createState() =>
      _EditorWindowVideoTimelineState();
}

class _EditorWindowVideoTimelineState extends State<EditorWindowVideoTimeline>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  late VideoCoverMotion _cover;
  Duration _last = Duration.zero;

  VideoEditController get _video => _place.video;
  EditorWindowVideoPlace get _place => EditorWindowVideoPlace(widget.surface);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _cover = _follow();
  }

  VideoCoverMotion _follow() => VideoCoverMotion(
    _video,
    flies: () => mounted && widget.surface.place != null && _place.rect != null,
  )..addListener(_onCover);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _applyTiming();
  }

  @override
  void didUpdateWidget(EditorWindowVideoTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.surface != widget.surface) {
      _cover.dispose();
      _cover = _follow();
    }
    _applyTiming();
  }

  void _applyTiming() {
    final timing = widget.look.motion.cover;
    _cover.timing = MediaQuery.disableAnimationsOf(context)
        ? timing.withoutMotion
        : timing;
  }

  @override
  void dispose() {
    _cover.dispose();
    _ticker.dispose();
    super.dispose();
  }

  // The time runs only while something moves.
  void _onCover() {
    if (_cover.isMoving == _ticker.isActive) return;
    if (_ticker.isActive) return _ticker.stop();
    _last = Duration.zero;
    unawaited(_ticker.start());
  }

  void _onTick(Duration elapsed) {
    final passed = elapsed - _last;
    _last = elapsed;
    _cover.advance(passed);
  }

  // The window and the picture in it, from the top left corner of [context].
  (Rect, Rect?)? _placesFrom(BuildContext context) {
    final both = switch ((
      context.findRenderObject(),
      widget.surface.place?.findRenderObject(),
    )) {
      (final RenderBox box, final RenderBox window) when window.hasSize => (
        box,
        window,
      ),
      _ => null,
    };
    if (both == null) return null;
    final (box, window) = both;
    final shift = -box.localToGlobal(Offset.zero, ancestor: window);
    return (
      (Offset.zero & window.size).shift(shift),
      _place.rect?.shift(shift),
    );
  }

  @override
  Widget build(BuildContext context) {
    final EditorLook(:labels) = widget.look;
    final tokens = widget.look.tokens.window.video;
    final style = DefaultTextStyle.of(context).style.merge(tokens.track.word);
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        EditorVideoTrackView(
          source: EditorVideoTimeline(
            _video,
            labels,
            keepsPlayhead: tokens.track.keepsPlayhead,
          ),
          look: widget.look,
          tokens: tokens.track,
        ),
        IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _TimesPainter(
                video: _video,
                tokens: tokens,
                style: style,
                scaler: MediaQuery.textScalerOf(context),
              ),
            ),
          ),
        ),
        if (_video.policy.coversByHead)
          IgnorePointer(
            child: CustomPaint(
              painter: _CoverPainter(
                surface: widget.surface,
                cover: _cover,
                tokens: tokens,
                places: () => _placesFrom(context),
              ),
            ),
          ),
      ],
    );
  }
}

/// Where a time of [video] lies on a timeline of [width], also before the
/// timeline has told the engine its place.
double _xOf(
  VideoEditController video,
  Duration time,
  EditorWindowVideoTokens tokens,
  double width,
) {
  final edge = tokens.track.side + tokens.track.handle;
  return video.xOf(time) ??
      edge +
          (width - 2 * edge) *
              time.inMicroseconds /
              video.source.duration.inMicroseconds;
}

class _TimesPainter extends CustomPainter {
  _TimesPainter({
    required this.video,
    required this.tokens,
    required this.style,
    required this.scaler,
  }) : super(repaint: Listenable.merge([video, video.strip]));

  final VideoEditController video;
  final EditorWindowVideoTokens tokens;
  final TextStyle style;
  final TextScaler scaler;

  TextPainter _word(String text, double width) => TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: width);

  @override
  void paint(Canvas canvas, Size size) {
    final VideoEditState(:range, :output) = video.value;
    final isWhole = range.duration >= video.source.duration;
    final times = _word(
      isWhole
          ? EditorLabels.exactTimeOf(range.duration)
          : '${EditorLabels.exactTimeOf(range.start)} – '
                '${EditorLabels.exactTimeOf(range.end)}',
      size.width,
    );
    final bytes = output.estimatedBytes;
    final weight = bytes == null
        ? null
        : _word(
            '${output.compression.passthrough ? '' : '~'}'
            '${EditorLabels.bytesOf(bytes)}',
            size.width,
          );
    final weightPlace = weight == null ? 0 : weight.width + tokens.timesGap;
    final hasWeight = times.width + weightPlace <= size.width;
    final middle =
        (_xOf(video, range.start, tokens, size.width) +
            _xOf(video, range.end, tokens, size.width)) /
        2;
    final room = size.width - (hasWeight ? weightPlace : 0) - times.width;
    double topOf(TextPainter word) => (tokens.times - word.height) / 2;
    times.paint(
      canvas,
      Offset(
        (middle - times.width / 2).clamp(0, math.max<double>(0, room)),
        topOf(times),
      ),
    );
    if (weight != null && hasWeight) {
      weight.paint(canvas, Offset(size.width - weight.width, topOf(weight)));
    }
    times.dispose();
    weight?.dispose();
  }

  @override
  bool shouldRepaint(_TimesPainter oldDelegate) =>
      oldDelegate.video != video ||
      oldDelegate.tokens != tokens ||
      oldDelegate.style != style ||
      oldDelegate.scaler != scaler;

  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (size) => const [];
}

class _CoverPainter extends CustomPainter {
  _CoverPainter({
    required this.surface,
    required this.cover,
    required this.tokens,
    required this.places,
  }) : super(
         repaint: Listenable.merge([
           surface.session.video,
           EditorWindowVideoPlace(surface).video.strip,
           cover,
         ]),
       );

  final EditSurfaceController surface;
  final VideoCoverMotion cover;
  final EditorWindowVideoTokens tokens;

  /// The window, and the picture in it, in the painter's coordinates.
  final (Rect, Rect?)? Function() places;

  VideoEditController get _video => EditorWindowVideoPlace(surface).video;
  EditPreview get _preview => switch (surface.session.preview) {
    final preview? => preview,
    null => throw StateError('The session has not loaded.'),
  };

  @override
  void paint(Canvas canvas, Size size) {
    if (!_video.value.canCover) return;
    final time = switch (_video.value.part?.cover) {
      VideoCover$Frame(:final time) => time,
      // A picture of the host's is no frame.
      VideoCover$Image() => null,
      null => _video.value.range.start,
    };
    if (time == null) return;
    final dot = Rect.fromCircle(
      center: Offset(
        _xOf(_video, time, tokens, size.width),
        tokens.track.top - tokens.dotRise,
      ),
      radius: (tokens.dot + (tokens.dotHeld - tokens.dot) * cover.dot) / 2,
    );
    canvas.drawOval(dot, Paint()..color = tokens.dotColor);
    if (!cover.isMoving && cover.bubble == 0) return;
    final (window, picture) = places() ?? (null, null);
    final bubble = _bubbleOver(dot.center.dx, window);
    if (cover.bubble case final share when share > 0) {
      _paintPicture(
        canvas,
        Rect.lerp(dot, bubble, share)!,
        opacity: share,
        line: 1,
      );
    }
    if ((cover.flight, picture) case (final share?, final picture?)) {
      _paintPicture(
        canvas,
        Rect.lerp(picture, bubble, share)!,
        opacity: 1,
        line: share * share,
      );
      if (cover.flash case final flash when flash > 0) {
        canvas.drawPath(
          _shapeOf(picture),
          Paint()
            ..color = tokens.flash.withValues(alpha: tokens.flash.a * flash),
        );
      }
    }
  }

  // With the shape of the result, on the dot and inside the window.
  Rect _bubbleOver(double x, Rect? window) {
    final frame = _preview.frame.size;
    final size = frame * (tokens.bubble / frame.longestSide);
    final left = x - size.width / 2;
    return Rect.fromLTWH(
      window == null
          ? left
          : left.clamp(
              window.left,
              math.max(window.left, window.right - size.width),
            ),
      -tokens.bubbleGap - size.height,
      size.width,
      size.height,
    );
  }

  Path _shapeOf(Rect rect) {
    final session = surface.session;
    return switch (session.crop.scene.value?.shape ??
        session.brief.frame.shape) {
      CropShape$Rect() => Path()..addRect(rect),
      CropShape$Ellipse() => Path()..addOval(rect),
      CropShape$RoundedRect(:final radius) =>
        Path()..addRRect(
          RRect.fromRectAndRadius(
            rect,
            Radius.circular(rect.shortestSide * radius),
          ),
        ),
    };
  }

  void _paintPicture(
    Canvas canvas,
    Rect rect, {
    required double opacity,
    required double line,
  }) {
    if (opacity <= 0 || rect.isEmpty) return;
    final width = tokens.bubbleLine;
    canvas
      ..saveLayer(
        rect.inflate(width),
        Paint()..color = Color.fromRGBO(0, 0, 0, opacity),
      )
      ..save()
      ..clipPath(_shapeOf(rect))
      ..drawRect(rect, Paint()..color = tokens.track.empty)
      ..translate(rect.left, rect.top);
    final preview = _preview;
    if (cover.frame?.image case final image?) {
      canvas.save();
      preview.frame.apply(canvas, rect.size);
      canvas
        ..drawImageRect(
          image,
          Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
          Offset.zero &
              Size(
                preview.sourceSize.width.toDouble(),
                preview.sourceSize.height.toDouble(),
              ),
          Paint()..filterQuality = ui.FilterQuality.medium,
        )
        ..restore();
    }
    // The paint and what else lies over the video.
    preview.paint(canvas, rect.size);
    canvas
      ..restore()
      ..drawPath(
        _shapeOf(rect.deflate(width / 2)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = tokens.bubbleColor.withValues(
            alpha: tokens.bubbleColor.a * line,
          ),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_CoverPainter oldDelegate) => true;
}
