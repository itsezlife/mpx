import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpx_editor/src/skin/editor_hold.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/window/window_video_tokens.dart';
import 'package:mpx_editor/src/video/video.dart';

/// The quality steps of a video in a window, each with its name under it. A
/// press or a drag over them chooses at once. A video with nothing to choose
/// has none.
class EditorWindowVideoQuality extends StatelessWidget {
  /// The steps of [video].
  const EditorWindowVideoQuality({
    required this.video,
    required this.look,
    super.key,
  });

  /// The engine.
  final VideoEditController video;

  /// The look.
  final EditorLook look;

  String _nameOf(VideoStepChoice choice) =>
      choice.isWhole ? look.labels.qualityWhole : '${choice.side}p';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: video,
    builder: (context, _) {
      final choices = video.stepChoices;
      if (choices.length < 2) return const SizedBox.shrink();
      return _build(context, choices, video.stepChoice);
    },
  );

  Widget _build(BuildContext context, List<VideoStepChoice> choices, int at) {
    final tokens = look.tokens.window.video;
    final isOff = video.value.quality.access != VideoQualityAccess.open;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final names = [for (final choice in choices) _nameOf(choice)];
    void choose(int index) =>
        video.selectStep(choices[index.clamp(0, choices.length - 1)].step);
    String nameAt(int index) => names[index.clamp(0, names.length - 1)];

    return Semantics(
      slider: true,
      enabled: !isOff,
      label: look.labels.quality,
      value: names[at],
      increasedValue: isOff ? null : nameAt(at + 1),
      decreasedValue: isOff ? null : nameAt(at - 1),
      onIncrease: isOff ? null : () => choose(at + 1),
      onDecrease: isOff ? null : () => choose(at - 1),
      excludeSemantics: true,
      child: IgnorePointer(
        ignoring: isOff,
        child: Opacity(
          opacity: isOff ? tokens.qualityOff : 1,
          child: MouseRegion(
            cursor: tokens.qualityCursor,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final line = _Line(tokens, choices.length, width);
                void chooseAt(double x) =>
                    choose(line.nearestTo(isRtl ? width - x : x));
                return RawGestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  gestures: {
                    EditorHoldRecognizer:
                        GestureRecognizerFactoryWithHandlers<
                          EditorHoldRecognizer
                        >(
                          EditorHoldRecognizer.new,
                          (recognizer) => recognizer
                            ..onDown = (event) {
                              chooseAt(event.localPosition.dx);
                              return true;
                            }
                            ..onMove = (_, x) => chooseAt(x),
                        ),
                  },
                  child: TweenAnimationBuilder(
                    tween: Tween<double>(end: at.toDouble()),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : look.motion.qualityStep,
                    curve: look.motion.qualityStepCurve,
                    builder: (context, mark, _) => CustomPaint(
                      size: Size.infinite,
                      painter: _QualityPainter(
                        names: names,
                        at: at,
                        mark: mark,
                        tokens: tokens,
                        style: DefaultTextStyle.of(
                          context,
                        ).style.merge(tokens.track.word),
                        scaler: MediaQuery.textScalerOf(context),
                        isRtl: isRtl,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Where [count] steps lie on [width].
@immutable
final class _Line {
  const _Line(this.tokens, this.count, this.width);

  final EditorWindowVideoTokens tokens;
  final int count;
  final double width;

  double get _edge => tokens.track.stepSide + tokens.track.stepDot;

  double xOf(int index) =>
      _edge + (width - 2 * _edge) * index / math.max(1, count - 1);

  int nearestTo(double x) => ((x - _edge) / (width - 2 * _edge) * (count - 1))
      .round()
      .clamp(0, count - 1);
}

class _QualityPainter extends CustomPainter {
  const _QualityPainter({
    required this.names,
    required this.at,
    required this.mark,
    required this.tokens,
    required this.style,
    required this.scaler,
    required this.isRtl,
  });

  final List<String> names;
  final int at;
  final double mark;
  final EditorWindowVideoTokens tokens;
  final TextStyle style;
  final TextScaler scaler;
  final bool isRtl;

  @override
  void paint(Canvas canvas, Size size) {
    final line = _Line(tokens, names.length, size.width);
    double xOf(int index) =>
        isRtl ? size.width - line.xOf(index) : line.xOf(index);
    // How much of the mark each step has.
    final shares = [
      for (var i = 0; i < names.length; i++)
        math.max<double>(0, 1 - (i - mark).abs()),
    ];
    final track = tokens.track;
    final y = tokens.qualityLine;
    double radiusOf(int index) =>
        track.stepDot + (track.stepChosen - track.stepDot) * shares[index];
    for (var i = 0; i < names.length; i++) {
      canvas.drawCircle(
        Offset(xOf(i), y),
        radiusOf(i),
        Paint()
          ..color = track.stepActive.withValues(
            alpha:
                track.stepActive.a *
                (tokens.qualityDot + (1 - tokens.qualityDot) * shares[i]),
          ),
      );
      if (i == names.length - 1) continue;
      final (from, to) = (
        line.xOf(i) + radiusOf(i) + track.stepGap,
        line.xOf(i + 1) - radiusOf(i + 1) - track.stepGap,
      );
      if (to <= from) continue;
      canvas.drawRRect(
        RRect.fromLTRBR(
          isRtl ? size.width - to : from,
          y - track.stepLine / 2,
          isRtl ? size.width - from : to,
          y + track.stepLine / 2,
          Radius.circular(track.stepLine / 2),
        ),
        Paint()..color = track.stepRest,
      );
    }
    _paintNames(canvas, size, xOf);
  }

  void _paintNames(Canvas canvas, Size size, double Function(int) xOf) {
    final words = [
      for (final name in names)
        TextPainter(
          text: TextSpan(text: name, style: style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: 1,
        )..layout(),
    ];
    final whole = words.fold<double>(
      (words.length - 1) * words.first.height,
      (sum, word) => sum + word.width,
    );
    final areAll = whole <= size.width;
    for (final (i, word) in words.indexed) {
      if (areAll || i == at) {
        // Without room for all, the one that counts stands in the middle.
        final x = areAll ? xOf(i) : size.width / 2;
        final most = math.max<double>(0, size.width - word.width);
        word.paint(
          canvas,
          Offset((x - word.width / 2).clamp(0, most), tokens.qualityWords),
        );
      }
      word.dispose();
    }
  }

  @override
  bool shouldRepaint(_QualityPainter oldDelegate) =>
      oldDelegate.at != at ||
      oldDelegate.mark != mark ||
      oldDelegate.tokens != tokens ||
      oldDelegate.style != style ||
      oldDelegate.scaler != scaler ||
      oldDelegate.isRtl != isRtl ||
      !_areEqual(oldDelegate.names, names);

  static bool _areEqual(List<String> one, List<String> other) =>
      one.length == other.length &&
      one.indexed.every((it) => other[it.$1] == it.$2);
}
