import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/window/window_tokens.dart';

/// The backdrop of a window: what is behind the editor, blurred, under a tint
/// that follows the app's theme from light to dark.
///
/// While the surface opens and closes ([EditOpening]) the blurred page comes
/// over the page as it is, which is dimmed meanwhile. It reads what is painted
/// behind it, so nothing around it may fade it.
class EditorBackdrop extends StatelessWidget {
  /// The backdrop in [look].
  const EditorBackdrop({required this.look, super.key});

  /// The look.
  final EditorLook look;

  @override
  Widget build(BuildContext context) {
    final tokens = look.tokens.window.backdrop;
    final share = EditOpening.of(context) ?? kAlwaysCompleteAnimation;
    return TweenAnimationBuilder(
      tween: ColorTween(
        end: switch (Theme.of(context).brightness) {
          Brightness.dark => tokens.tint,
          Brightness.light => tokens.tintOverLight,
        },
      ),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : look.motion.backdrop,
      builder: (context, tint, _) => ListenableBuilder(
        listenable: share,
        builder: (context, _) =>
            _Blurred(share: share.value, tint: tint!, tokens: tokens),
      ),
    );
  }
}

class _Blurred extends StatelessWidget {
  const _Blurred({
    required this.share,
    required this.tint,
    required this.tokens,
  });

  final double share;
  final Color tint;
  final EditorBackdropTokens tokens;

  @override
  Widget build(BuildContext context) {
    // The dim is under the blur, which reads it: what it took is given back.
    // Once the blurred page hides the page there is nothing to dim.
    final dim = share == 1
        ? 0.0
        : tokens.dim.a * tokens.dimCurve.transform(share);
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: tokens.dim.withValues(alpha: dim)),
        if (share > 0)
          ClipRect(
            child: BackdropFilter(
              filter: ui.ImageFilter.compose(
                outer: ColorFilter.matrix(_matrixOf(dim)),
                inner: ui.ImageFilter.blur(
                  sigmaX: tokens.blur,
                  sigmaY: tokens.blur,
                  tileMode: TileMode.mirror,
                ),
              ),
              child: const SizedBox.expand(),
            ),
          ),
      ],
    );
  }

  // The tint, the dim taken back, and as much of it all as is there.
  List<double> _matrixOf(double dim) {
    final kept = (1 - tint.a) / (1 - dim);
    double added(double tinted, double dimmed) =>
        (tinted * tint.a - dimmed * dim * kept) * 255;
    return [
      ...[kept, 0, 0, 0, added(tint.r, tokens.dim.r)],
      ...[0, kept, 0, 0, added(tint.g, tokens.dim.g)],
      ...[0, 0, kept, 0, added(tint.b, tokens.dim.b)],
      ...[0, 0, 0, share, 0],
    ];
  }
}
