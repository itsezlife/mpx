import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_end_slot.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/editor_tokens.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// The row outside of the tools: closes, enters each mode the item has, sets
/// what goes beside the edit, finishes.
class EditorToolRow extends StatelessWidget {
  /// The row of [surface].
  const EditorToolRow({
    required this.surface,
    required this.look,
    this.modes = EditMode.values,
    this.homeActions = const [],
    this.end,
    super.key,
  });

  static const double _side = 8;
  static const double _gap = 8;
  static const double _close = 44;
  static const double _done = 52;
  static const double _plate = 44;

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  /// The modes to show, of those the item has tools for.
  final List<EditMode> modes;

  /// What the tool the surface rests in offers here: glyph buttons, each as
  /// wide as its place.
  final List<Widget> homeActions;

  /// The host's button beside the one that finishes; see [EditorEndSlot].
  final Widget? end;

  /// The photo's quality in the settings of [session], among the tools.
  static Widget qualityOf(EditSession session, EditorLook look) =>
      ValueListenableBuilder(
        valueListenable: session.settings,
        builder: (context, settings, _) => EditorPhotoQuality(
          photoHd: settings.photoHd,
          look: look,
          onPressed: () => session.setPhotoHd(photoHd: !settings.photoHd),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels, :glyphs) = look;
    final EditSurfaceController(:session, :slots, :home) = surface;
    final homeMode = home == null ? null : EditMode.of(home);
    final hasEnds = !slots.hasOwnEnd;
    final items = [
      ...homeActions,
      for (final mode in modes)
        if (surface.toolsOf(mode) case [final first, ...] when mode != homeMode)
          EditorGlyphButton(
            glyph: glyphs.of(first),
            label: labels.nameOf(first),
            tokens: tokens,
            isAccented: surface.hasEditsOf(mode),
            width: double.infinity,
            onPressed: () => surface.enter(first),
          ),
      if (session.brief.hdOutput != null &&
          session.brief.tools.contains(EditTool.quality))
        qualityOf(session, look),
    ];
    return EditorRowShade(
      tokens: tokens,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: _side),
        child: Row(
          children: [
            if (hasEnds)
              EditorRoundButton(
                width: _close,
                height: _plate,
                look: look,
                label: labels.cancel,
                onPressed: surface.close,
              ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: hasEnds ? _gap : 0),
                child: EditorToolPlate(tokens: tokens, items: items),
              ),
            ),
            if (hasEnds)
              EditorRoundButton(
                width: _done,
                height: _plate,
                look: look,
                label: labels.done,
                isMain: true,
                onPressed: surface.done,
              ),
            if (end case final end?) ...[const SizedBox(width: _gap), end],
          ],
        ),
      ),
    );
  }
}

/// The ground of a row of tools at the bottom of a picture: a shade that gets
/// denser downwards, and room for the system's bar.
class EditorRowShade extends StatelessWidget {
  /// Puts [child] on the shade.
  const EditorRowShade({required this.tokens, required this.child, super.key});

  /// The look.
  final EditorTokens tokens;

  /// The row.
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [tokens.rowShade.withValues(alpha: 0), tokens.rowShade],
      ),
    ),
    child: SafeArea(top: false, child: child),
  );
}

/// The tools of a row on one plate in its middle: places of one width, which
/// get narrower together where there are many. Nothing without [items].
class EditorToolPlate extends StatelessWidget {
  /// Puts [items] on a plate, each as wide as its place.
  const EditorToolPlate({required this.tokens, required this.items, super.key});

  static const double _height = 44;
  static const double _item = 56;

  /// The look.
  final EditorTokens tokens;

  /// The buttons.
  final List<Widget> items;

  @override
  Widget build(BuildContext context) => items.isEmpty
      ? const SizedBox.shrink()
      : LayoutBuilder(
          builder: (context, constraints) {
            final item = math.min(
              _item,
              (constraints.maxWidth - 4) / items.length,
            );
            return Center(
              child: SizedBox(
                height: _height,
                child: EditorPill(
                  tokens: tokens,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final child in items)
                          SizedBox(width: item, child: child),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
}

/// Closes or finishes the edit, on a plate of its own.
class EditorRoundButton extends StatelessWidget {
  /// Creates the button.
  const EditorRoundButton({
    required this.width,
    required this.look,
    required this.label,
    required this.onPressed,
    this.height = 44,
    this.isMain = false,
    super.key,
  });

  /// How wide it is.
  final double width;

  /// How high it is.
  final double height;

  /// The look.
  final EditorLook look;

  /// What screen readers say.
  final String label;

  /// What it does.
  final VoidCallback onPressed;

  /// Whether it finishes: a check mark on the accent, else a cross.
  final bool isMain;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :glyphs) = look;
    // The press shows on the plate, not under it.
    return EditorPill(
      tokens: tokens,
      fill: isMain ? tokens.accent : null,
      child: EditorPress(
        label: label,
        onPressed: onPressed,
        shape: EditorPressShape.circle(height / 2),
        child: SizedBox(
          width: width,
          height: height,
          child: Center(
            child: EditorGlyphView(
              isMain ? glyphs.done : glyphs.close,
              color: isMain ? tokens.onAccent : tokens.foreground,
            ),
          ),
        ),
      ),
    );
  }
}

/// Two letters in a frame that say in which quality the photo goes.
class EditorPhotoQuality extends StatelessWidget {
  /// Shows [photoHd]; it is disabled without [onPressed].
  const EditorPhotoQuality({
    required this.photoHd,
    required this.look,
    required this.onPressed,
    super.key,
  });

  /// Whether the photo goes in high quality.
  final bool photoHd;

  /// The look.
  final EditorLook look;

  /// Chooses the other quality; null while it cannot be chosen.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels) = look;
    return EditorPress(
      label: labels.photoQuality,
      isSelected: photoHd,
      shape: const EditorPressShape.circle(20),
      onPressed: onPressed,
      child: SizedBox(
        height: tokens.barExtent,
        child: Center(
          child: Container(
            constraints: const BoxConstraints(minWidth: 21.33),
            height: 17.33,
            padding: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: tokens.foreground,
                width: 1.33,
                strokeAlign: BorderSide.strokeAlignCenter,
              ),
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                photoHd ? labels.photoHd : labels.photoSd,
                maxLines: 1,
                softWrap: false,
                // A sign, not a text: as large as the glyphs beside it.
                textScaler: TextScaler.noScaling,
                style: DefaultTextStyle.of(context).style
                    .merge(tokens.barButton)
                    .copyWith(
                      color: tokens.foreground,
                      fontSize: 10.6,
                      height: 1,
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The bar of an open tool: drops what was done in it, or keeps it.
///
/// What is between the two stands in the middle of the bar and has its room
/// first, so it must have a width of its own; the two words share the rest.
class EditorModeBar extends StatelessWidget {
  /// The bar of [surface].
  const EditorModeBar({
    required this.surface,
    required this.look,
    this.actions,
    this.fill,
    super.key,
  });

  // Kept for each of the words.
  static const double _end = 56;

  // The bar is not higher with a larger text, and the two words are to be as
  // large as each other.
  static const double _maxText = 1.3;

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  /// Between the two.
  final Widget? actions;

  /// Behind it; the tokens' when null.
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels) = look;
    return Material(
      color: fill ?? tokens.barFill,
      child: SafeArea(
        top: false,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: _maxText,
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: EditorButton(
                      label: labels.cancel,
                      tokens: tokens,
                      padding: 20,
                      isCapital: tokens.barCapitals,
                      onPressed: surface.cancel,
                    ),
                  ),
                ),
                if (actions case final actions?)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: math.max(0, constraints.maxWidth - 2 * _end),
                    ),
                    child: actions,
                  ),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: EditorButton(
                      label: labels.done,
                      tokens: tokens,
                      padding: 20,
                      isCapital: tokens.barCapitals,
                      isAccented: true,
                      onPressed: surface.accept,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
