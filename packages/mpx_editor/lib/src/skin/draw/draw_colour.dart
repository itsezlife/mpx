import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/color/color.dart';
import 'package:mpx_editor/src/color/color_painting.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/skin/draw/draw_actions.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/menu/editor_menu.dart';
import 'package:mpx_editor/src/skin/menu/editor_popover.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// The colour of the brush or the text, in a ring of all colours. A tap opens
/// the palette, and from there all of them.
class EditorColourButton extends StatelessWidget {
  /// The button on [actions].
  const EditorColourButton({
    required this.actions,
    required this.look,
    this.onPressed,
    super.key,
  });

  static const double _side = 24;

  /// What it sets.
  final EditorDrawActions actions;

  /// The look.
  final EditorLook look;

  /// Shows the colours another way than beside the button.
  final VoidCallback? onPressed;

  Future<void> _open(BuildContext context) async {
    final surface = actions.surface;
    final anchor = EditorMenu.anchorOf(context);
    if (anchor == null) return;
    final wantsAll = await surface.popups.show<bool>(
      // A text is typed on in its new colour.
      keepsKeyboard: true,
      (context, close) => ListenableBuilder(
        listenable: actions.changes,
        builder: (context, _) => _Palette(
          actions: actions,
          look: look,
          anchor: anchor,
          onClose: close,
          onAll: () => close(true),
        ),
      ),
    );
    if ((wantsAll ?? false) && context.mounted) {
      await EditorAllColoursButton.open(context, actions: actions, look: look);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colour = actions.colour;
    final tokens = look.draw.tokens;
    return EditorPress(
      label: look.draw.labels.colour,
      shape: const EditorPressShape.circle(20),
      onPressed: colour == null
          ? null
          : onPressed ?? () => unawaited(_open(context)),
      child: SizedBox(
        height: tokens.pillExtent,
        child: Center(
          child: SizedBox.square(
            dimension: _side,
            child: TweenAnimationBuilder(
              tween: ColorTween(
                end: colour == null
                    ? const Color(0x00000000)
                    : Color(colour.argb),
              ),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : tokens.fades,
              curve: tokens.fadesCurve,
              builder: (context, colour, _) => CustomPaint(
                painter: _RingPainter(
                  colour!,
                  tokens: look.colourTokens,
                  opacity: actions.colour == null
                      ? EditorPressScope.of(context).off
                      : 1,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens all colours for the brush or the text, with the eyedropper.
class EditorAllColoursButton extends StatelessWidget {
  /// The button on [actions].
  const EditorAllColoursButton({
    required this.actions,
    required this.look,
    super.key,
  });

  /// What it sets.
  final EditorDrawActions actions;

  /// The look.
  final EditorLook look;

  /// Lets the user choose a colour for [actions], of all there are or from the
  /// picture.
  static Future<void> open(
    BuildContext context, {
    required EditorDrawActions actions,
    required EditorLook look,
  }) async {
    void take(EditColor colour) {
      actions.setColour(colour);
      actions.surface.palette.take(colour);
    }

    final surface = actions.surface;
    final colour = actions.colour;
    if (colour == null) return;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    EditColor? tried;
    final pick = await ColorPickerSheet.show(
      context,
      color: colour,
      hasEyedropper: surface.session.preview is EditPreview$Photo,
      canCancel: surface.policy.cancelsColours,
      accent: look.tokens.accent,
      tokens: look.colourTokens,
      labels: look.colours,
      onChanged: (colour) {
        tried = colour;
        actions.setColour(colour, isDone: false);
      },
    );
    switch (pick) {
      case ColorPick$Color(:final color):
        take(color);
      case ColorPick$Eyedropper():
        final taken = await surface.takeColour(pixelRatio: pixelRatio);
        if (taken != null) {
          take(taken);
        } else if (surface.policy.cancelsColours) {
          actions.setColour(colour);
        } else if (tried case final colour?) {
          // The last colour tried stays, as it does when the sheet is put away.
          take(colour);
        }
      case ColorPick$Cancelled():
        // What was tried made no step, nor does this.
        actions.setColour(colour);
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) => _AllColours(
    look: look,
    onPressed: () => unawaited(open(context, actions: actions, look: look)),
  );
}

/// The colours one tap away, over the row they are for.
class _Palette extends StatelessWidget {
  const _Palette({
    required this.actions,
    required this.look,
    required this.anchor,
    required this.onClose,
    required this.onAll,
  });

  static const double _maxWidth = 376;

  final EditorDrawActions actions;
  final EditorLook look;
  final Rect anchor;
  final VoidCallback onClose;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context) => EditorPopover(
    anchor: anchor,
    label: look.draw.labels.colour,
    tokens: look.draw.popover,
    padding: EditorMenu.paddingOf(context),
    maxWidth: _maxWidth,
    onOutdated: onClose,
    builder: (context, share) => Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: ColorLine(
              palette: actions.surface.palette,
              color: actions.colour ?? const EditColor(0xFFFFFFFF),
              tokens: look.colourTokens,
              labels: look.colours,
              onPicked: (colour) {
                actions.setColour(colour);
                onClose();
              },
            ),
          ),
          _AllColours(look: look, onPressed: onAll),
        ],
      ),
    ),
  );
}

class _AllColours extends StatelessWidget {
  const _AllColours({required this.look, required this.onPressed});

  final EditorLook look;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => EditorPress(
    label: look.labels.allColours,
    onPressed: onPressed,
    child: SizedBox.square(
      dimension: 44,
      child: Center(
        child: SizedBox.square(
          dimension: 28,
          child: CustomPaint(
            painter: _RingPainter(null, tokens: look.colourTokens),
          ),
        ),
      ),
    ),
  );
}

/// All hues in a ring around a colour, or in a full circle.
class _RingPainter extends CustomPainter {
  const _RingPainter(this.colour, {required this.tokens, this.opacity = 1});

  static const double _width = 2;
  static const SweepGradient _hues = SweepGradient(
    colors: [
      Color(0xFFEB4B4B),
      Color(0xFFEE82EE),
      Color(0xFF6080E4),
      Color(0xFF00FFFF),
      Color(0xFF8FCE00),
      Color(0xFFFFFF00),
      Color(0xFFFFA500),
      Color(0xFFEB4B4B),
    ],
  );

  final Color? colour;
  final ColorTokens tokens;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final place = Offset.zero & size;
    final hues = Paint()
      ..shader = _hues.createShader(place)
      ..color = Color.fromRGBO(0, 0, 0, opacity);
    final colour = this.colour;
    if (colour == null) {
      canvas.drawOval(place, hues);
      return;
    }
    final radius = size.shortestSide / 2 - _width / 2;
    canvas.drawCircle(
      place.center,
      radius,
      hues
        ..style = PaintingStyle.stroke
        ..strokeWidth = _width,
    );
    if (colour.a == 0) return;
    ColorPainting.swatch(
      canvas,
      place.center,
      radius - 3,
      EditColor(colour.toARGB32()),
      tokens,
    );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.colour != colour ||
      oldDelegate.tokens != tokens ||
      oldDelegate.opacity != opacity;
}
