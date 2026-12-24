import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_hold.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/editor_tokens.dart';
import 'package:mpx_editor/src/video/video.dart';

/// The quality steps of a video on a line, from the smallest file to the
/// largest. A finger chooses by a tap or by sliding over them, and what it
/// chooses holds at once.
class EditorVideoQualitySteps extends StatelessWidget {
  /// The steps of [video].
  const EditorVideoQualitySteps({
    required this.video,
    required this.look,
    super.key,
  });

  // Beside the first and the last step.
  static const double _side = 18;

  /// The engine.
  final VideoEditController video;

  /// The look.
  final EditorLook look;

  void _choose(List<CompressionPreset> steps, double x, double width) {
    final at = _Steps(steps.length, width).nearestTo(x);
    video.selectStep(steps[at]);
  }

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels) = look;
    final VideoQuality(:steps, :step) = video.value.quality;
    final at = steps.indexOf(step);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    void move(int by) =>
        video.selectStep(steps[(at + by).clamp(0, steps.length - 1)]);
    String nameOf(int index) {
      final MediaDimensions(:width, :height) = video.source.dimensions;
      final most = steps[index.clamp(0, steps.length - 1)].maxSide;
      final scale = math.min(1, most / math.max(width, height));
      return '${(math.min(width, height) * scale).round()}p';
    }

    return Semantics(
      slider: true,
      label: labels.quality,
      value: nameOf(at),
      increasedValue: nameOf(at + 1),
      decreasedValue: nameOf(at - 1),
      onIncrease: () => move(1),
      onDecrease: () => move(-1),
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          double place(double x) => isRtl ? width - x : x;
          return RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            gestures: {
              EditorHoldRecognizer:
                  GestureRecognizerFactoryWithHandlers<EditorHoldRecognizer>(
                    EditorHoldRecognizer.new,
                    (recognizer) => recognizer
                      ..onDown = (event) {
                        _choose(steps, place(event.localPosition.dx), width);
                        return true;
                      }
                      ..onMove = (_, x) => _choose(steps, place(x), width),
                  ),
            },
            child: CustomPaint(
              painter: _StepsPainter(
                count: steps.length,
                at: at,
                tokens: tokens.video,
                isRtl: isRtl,
              ),
              child: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  height: _StepsPainter.wordExtent,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: _side),
                    child: Row(
                      children: [
                        for (final (word, alignment) in [
                          (labels.qualityLow, AlignmentDirectional.centerStart),
                          (labels.qualityHigh, AlignmentDirectional.centerEnd),
                        ])
                          Expanded(
                            child: EditorWord(
                              word,
                              alignment: alignment,
                              style: tokens.video.word,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Where the steps lie on a line of [width].
@immutable
final class _Steps {
  const _Steps(this.count, this.width);

  final int count;
  final double width;

  static const double _edge = EditorVideoQualitySteps._side + 4;

  double xOf(int index) =>
      count < 2 ? width / 2 : _edge + (width - 2 * _edge) * index / (count - 1);

  int nearestTo(double x) => count < 2
      ? 0
      : ((x - _edge) / (width - 2 * _edge) * (count - 1)).round().clamp(
          0,
          count - 1,
        );
}

class _StepsPainter extends CustomPainter {
  const _StepsPainter({
    required this.count,
    required this.at,
    required this.tokens,
    required this.isRtl,
  });

  /// The words over the line.
  static const double wordExtent = 24;

  static const double _dot = 4;
  static const double _chosen = 6;
  static const double _gap = 2;
  static const double _line = 3;

  final int count;
  final int at;
  final EditorVideoTokens tokens;
  final bool isRtl;

  @override
  void paint(Canvas canvas, Size size) {
    if (isRtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    final steps = _Steps(count, size.width);
    final y = wordExtent + (size.height - wordExtent) / 2 - 2;
    // One path to a colour: where the parts meet nothing gets denser.
    for (final (isActive, color) in [
      (false, tokens.stepRest),
      (true, tokens.stepActive),
    ]) {
      final path = Path();
      for (var i = 0; i < count; i++) {
        if ((i <= at) == isActive) {
          path.addOval(
            Rect.fromCircle(
              center: Offset(steps.xOf(i), y),
              radius: i == at ? _chosen : _dot,
            ),
          );
        }
        if (i == count - 1 || (i < at) != isActive) continue;
        path.addRect(
          Rect.fromLTRB(
            steps.xOf(i) + (i == at ? _chosen : _dot) + _gap,
            y - _line / 2,
            steps.xOf(i + 1) - (i + 1 == at ? _chosen : _dot) - _gap,
            y + _line / 2,
          ),
        );
      }
      canvas.drawPath(path, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_StepsPainter oldDelegate) =>
      oldDelegate.count != count ||
      oldDelegate.at != at ||
      oldDelegate.tokens != tokens ||
      oldDelegate.isRtl != isRtl;
}
