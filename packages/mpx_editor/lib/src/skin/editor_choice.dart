import 'package:flutter/material.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// One of several round choices, in a colour of its own: a ring that fills
/// when it is chosen.
class EditorRadio extends StatelessWidget {
  /// Creates the choice.
  const EditorRadio({
    required this.look,
    required this.color,
    required this.isOn,
    this.size = 20,
    super.key,
  });

  /// The look.
  final EditorLook look;

  /// Its colour.
  final Color color;

  /// Whether it is chosen.
  final bool isOn;

  /// Its diameter.
  final double size;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween<double>(end: isOn ? 1 : 0),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : look.motion.choice,
    curve: look.motion.choiceCurve,
    builder: (context, share, _) => CustomPaint(
      size: Size.square(size),
      painter: _RadioPainter(share, color),
    ),
  );
}

/// A choice with its name below: a glyph or an [EditorRadio] on top.
class EditorOption extends StatelessWidget {
  /// A choice with a sign.
  EditorOption.glyph({
    required EditorLook look,
    required EditorGlyph glyph,
    required String label,
    required bool isOn,
    required VoidCallback onPressed,
    double width = 100,
    Key? key,
  }) : this._(
         label: label,
         isOn: isOn,
         onPressed: onPressed,
         width: width,
         gap: 2,
         style: look.tokens.option,
         color: isOn ? look.tokens.accent : look.tokens.foreground,
         sign: EditorGlyphView(
           glyph,
           color: isOn ? look.tokens.accent : look.tokens.foreground,
           isOn: isOn,
         ),
         key: key,
       );

  /// A round choice; the name has its [color].
  EditorOption.radio({
    required EditorLook look,
    required Color color,
    required String label,
    required bool isOn,
    required VoidCallback onPressed,
    double width = 60,
    Key? key,
  }) : this._(
         label: label,
         isOn: isOn,
         onPressed: onPressed,
         width: width,
         gap: 8,
         style: look.tokens.small,
         color: color,
         sign: SizedBox.square(
           dimension: 30,
           child: Center(
             child: EditorRadio(look: look, color: color, isOn: isOn),
           ),
         ),
         key: key,
       );

  const EditorOption._({
    required this.label,
    required this.isOn,
    required this.onPressed,
    required this.width,
    required this.gap,
    required this.style,
    required this.color,
    required this.sign,
    super.key,
  });

  /// Its name.
  final String label;

  /// Whether it is chosen.
  final bool isOn;

  /// Chooses it.
  final VoidCallback onPressed;

  /// How wide it is, the room to the next one with it.
  final double width;

  /// Between the sign and the name.
  final double gap;

  /// The type of the name.
  final TextStyle style;

  /// The colour of the name.
  final Color color;

  /// What stands on top.
  final Widget sign;

  @override
  Widget build(BuildContext context) => EditorPress(
    label: label,
    isSelected: isOn,
    onPressed: onPressed,
    shape: const EditorPressShape.circle(32),
    child: SizedBox(
      width: width,
      height: 60,
      child: Column(
        children: [
          sign,
          SizedBox(height: gap),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: EditorWord(
                label,
                alignment: Alignment.topCenter,
                style: style.copyWith(color: color),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The ring gets thicker inwards until it is a disc, then a gap opens between
/// the ring and the dot in its middle.
class _RadioPainter extends CustomPainter {
  const _RadioPainter(this.share, this.color);

  static const double _ring = 2;

  final double share;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final whole = size.width / 2;
    // The ring is 1 smaller half way.
    final outer = whole - (share <= 0.5 ? share * 2 : 2 - share * 2);
    final inner = outer - _ring;
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: center, radius: outer));
    if (share <= 0.5) {
      path.addOval(
        Rect.fromCircle(center: center, radius: inner * (1 - share * 2)),
      );
    } else {
      final dot = whole / 2;
      path
        ..addOval(Rect.fromCircle(center: center, radius: inner))
        ..addOval(
          Rect.fromCircle(
            center: center,
            radius: dot + (inner - dot) * (2 - share * 2),
          ),
        );
    }
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_RadioPainter oldDelegate) =>
      oldDelegate.share != share || oldDelegate.color != color;
}
