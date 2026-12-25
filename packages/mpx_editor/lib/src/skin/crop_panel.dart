import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mpx_editor/src/crop/crop.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/column/column_parts.dart';
import 'package:mpx_editor/src/skin/crop_corners.dart';
import 'package:mpx_editor/src/skin/crop_wheel.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/editor_tokens.dart';
import 'package:mpx_editor/src/skin/window/window_bar.dart';
import 'package:mpx_editor/src/skin/window/window_video_controls.dart';
import 'package:mpx_editor/src/skin/window/window_video_picture.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// The crop's controls: the frame over the picture, the wheel between the
/// mirror and the turn, the ratios and the reset in the bar.
class EditorCropPanel extends EditModePanel {
  /// Creates the panel.
  const EditorCropPanel(this.look);

  /// The look.
  final EditorLook look;

  // Where the surface rests in the crop and there is no wheel, the turn and
  // the mirror are among the tools.
  bool _hasRow(EditSurfaceController surface) =>
      surface.session.crop.hasWheel ||
      surface.home == null && look.formOf(surface) != EditorForm.window;

  // A video that rests in the crop of a window has its controls with it.
  bool _hasVideo(EditSurfaceController surface) =>
      look.formOf(surface) == EditorForm.window &&
      surface.home != null &&
      surface.videoControls != null;

  @override
  EditPanelLayout layoutOf(
    BuildContext context,
    EditSurfaceController surface,
  ) => EditPanelLayout(
    extent: _hasVideo(surface)
        ? EditorWindowVideoControls.extentOf(surface, look)
        : _hasRow(surface)
        ? look.tokens.wheel.extent
        : 0,
    margin: EdgeInsets.all(look.tokens.cropMargin),
    fillsColumn: true,
  );

  @override
  Widget buildOverlay(BuildContext context, EditSurfaceController surface) {
    final frame = IgnorePointer(
      child: CustomPaint(
        painter: CropFramePainter(
          surface.session.crop,
          tokens: look.tokens.cropFrame,
        ),
        size: Size.infinite,
      ),
    );
    if (!_hasVideo(surface)) return frame;
    return Stack(
      fit: StackFit.expand,
      children: [
        frame,
        EditorWindowVideoPicture(surface: surface, look: look),
      ],
    );
  }

  @override
  Widget? buildControls(BuildContext context, EditSurfaceController surface) =>
      switch (look.formOf(surface)) {
        EditorForm.column => _Column(
          surface: surface,
          look: look,
          wheel: surface.session.crop.hasWheel ? _buildWheel(surface) : null,
        ),
        _ when _hasVideo(surface) => EditorWindowVideoControls(
          surface: surface,
          look: look,
        ),
        _ when !_hasRow(surface) => null,
        EditorForm.phone => _buildWheel(surface),
        EditorForm.window => EditorWindowPlate(
          look: look,
          child: _buildWheel(surface),
        ),
      };

  Widget _buildWheel(EditSurfaceController surface) {
    final crop = surface.session.crop;
    final tools = surface.session.brief.tools;
    final EditorLook(:tokens, :labels, :glyphs) = look;
    final EditorWheelTokens(:extent, :side) = tokens.wheel;
    return ListenableBuilder(
      listenable: crop,
      builder: (context, _) {
        final geometry = crop.value.geometry;
        return EditorCropWheel(
          crop: crop,
          look: look,
          start: tools.contains(EditTool.mirror)
              ? EditorGlyphButton(
                  glyph: glyphs.mirror,
                  label: labels.mirror,
                  tokens: tokens,
                  isAccented: geometry?.mirrored ?? false,
                  width: side,
                  height: extent,
                  onPressed: crop.mirror,
                )
              : null,
          end: tools.contains(EditTool.turn)
              ? EditorGlyphButton(
                  glyph: glyphs.turn,
                  label: labels.turn,
                  tokens: tokens,
                  isAccented: (geometry?.quarterTurns ?? 0) != 0,
                  width: side,
                  height: extent,
                  onPressed: crop.turn,
                )
              : null,
        );
      },
    );
  }

  @override
  Widget? buildActions(BuildContext context, EditSurfaceController surface) =>
      // The column and the window's bar have them with the rest.
      look.formOf(surface) == EditorForm.phone
      ? _Actions(surface: surface, look: look)
      : null;

  /// The turn and the mirror where they are not beside a wheel, and the reset:
  /// for the row of tools, where the crop is what the surface rests in. It
  /// follows `surface.session.crop`.
  List<Widget> buildHomeActions(EditSurfaceController surface) {
    final crop = surface.session.crop;
    final tools = surface.session.brief.tools;
    final geometry = crop.value.geometry;
    final EditorLook(:tokens, :labels, :glyphs) = look;
    return [
      if (!_hasRow(surface) && tools.contains(EditTool.turn))
        EditorGlyphButton(
          glyph: glyphs.turn,
          label: labels.turn,
          tokens: tokens,
          isAccented: (geometry?.quarterTurns ?? 0) != 0,
          width: double.infinity,
          onPressed: crop.turn,
        ),
      if (!_hasRow(surface) && tools.contains(EditTool.mirror))
        EditorGlyphButton(
          glyph: glyphs.mirror,
          label: labels.mirror,
          tokens: tokens,
          isAccented: geometry?.mirrored ?? false,
          width: double.infinity,
          onPressed: crop.mirror,
        ),
      if (EditorCropCorners.isOffered(surface))
        EditorCropCorners(
          surface: surface,
          look: look,
          builder: (open) => EditorGlyphButton(
            glyph: glyphs.corners,
            label: labels.corners,
            tokens: tokens,
            width: double.infinity,
            onPressed: open,
          ),
        ),
      if (crop.value.reset case final reset when reset != CropReset.none)
        EditorGlyphButton(
          glyph: glyphs.reset,
          label: reset == CropReset.auto ? labels.auto : labels.reset,
          tokens: tokens,
          width: double.infinity,
          onPressed: crop.reset,
        ),
    ];
  }
}

/// The crop in the column of a wide window: the wheel between its buttons, all
/// ratios, the reset.
class _Column extends StatelessWidget {
  const _Column({
    required this.surface,
    required this.look,
    required this.wheel,
  });

  final EditSurfaceController surface;
  final EditorLook look;
  final Widget? wheel;

  // Where no wheel is between them they have their names.
  Widget _buildTurns() {
    final EditSurfaceController(:session) = surface;
    final crop = session.crop;
    final geometry = crop.value.geometry;
    final EditorLook(:labels, :glyphs) = look;
    return EditorColumnPart(
      look: look,
      child: EditorCells(
        columns: 2,
        children: [
          if (session.brief.tools.contains(EditTool.mirror))
            EditorCell(
              look: look,
              glyph: glyphs.mirror,
              label: labels.mirror,
              isAccented: geometry?.mirrored ?? false,
              onPressed: crop.mirror,
            ),
          if (session.brief.tools.contains(EditTool.turn))
            EditorCell(
              look: look,
              glyph: glyphs.turn,
              label: labels.turn,
              isAccented: (geometry?.quarterTurns ?? 0) != 0,
              onPressed: crop.turn,
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final EditSurfaceController(:session) = surface;
    final crop = session.crop;
    final EditorLook(:labels) = look;
    return ListenableBuilder(
      listenable: crop,
      builder: (context, wheel) {
        final reset = crop.value.reset;
        return EditorColumn(
          look: look,
          scrollKey: EditMode.crop,
          children: [
            wheel ?? _buildTurns(),
            if (session.brief.tools.contains(EditTool.ratios) &&
                crop.ratios.length > 1)
              EditorColumnPart(
                look: look,
                title: labels.ratios,
                child: EditorCells(
                  columns: 3,
                  children: [
                    for (final ratio in crop.ratios)
                      EditorCell(
                        look: look,
                        label: labels.nameOfRatio(ratio),
                        isOn: crop.isLockedTo(ratio),
                        onPressed: () => crop.setRatio(ratio),
                      ),
                  ],
                ),
              ),
            if (EditorCropCorners.isOffered(surface))
              EditorColumnPart(
                look: look,
                child: EditorCropCorners(
                  surface: surface,
                  look: look,
                  builder: (open) => EditorCell(
                    look: look,
                    glyph: look.glyphs.corners,
                    label: labels.corners,
                    onPressed: open,
                  ),
                ),
              ),
            EditorColumnPart(
              look: look,
              child: EditorCell(
                look: look,
                label: reset == CropReset.auto ? labels.auto : labels.reset,
                onPressed: reset == CropReset.none ? null : crop.reset,
              ),
            ),
          ],
        );
      },
      child: wheel,
    );
  }
}

/// The ratios, and the reset while there is something to put back.
class _Actions extends StatefulWidget {
  const _Actions({required this.surface, required this.look});

  final EditSurfaceController surface;
  final EditorLook look;

  @override
  State<_Actions> createState() => _ActionsState();
}

class _ActionsState extends State<_Actions> {
  // While the list comes a second tap still reaches the button.
  bool _isPicking = false;

  // What the button said last: it goes away with its word.
  CropReset _reset = CropReset.reset;

  Future<void> _pickRatio() async {
    final surface = widget.surface;
    final crop = surface.session.crop;
    if (_isPicking || crop.unlockRatio()) return;
    _isPicking = true;
    try {
      final ratio = await EditorSheet.show<CropRatio>(
        context,
        barrierLabel: widget.look.labels.cancel,
        tokens: widget.look.colourTokens.sheet,
        builder: (context) => _RatioList(crop: crop, look: widget.look),
      );
      // The sheet may outlive the tool; this button may be gone before it, in
      // a window that got wide.
      if (ratio == null || surface.isOver) return;
      if (surface.value.mode == EditMode.crop) crop.setRatio(ratio);
    } finally {
      _isPicking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels, :glyphs, :motion) = widget.look;
    final crop = widget.surface.session.crop;
    final tools = widget.surface.session.brief.tools;
    return ListenableBuilder(
      listenable: crop,
      builder: (context, _) {
        final reset = crop.value.reset;
        final hasReset = reset != CropReset.none;
        if (hasReset) _reset = reset;
        final duration = MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : motion.reset;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (tools.contains(EditTool.ratios) && crop.ratios.length > 1)
              EditorGlyphButton(
                glyph: glyphs.ratios,
                label: labels.ratios,
                tokens: tokens,
                isAccented: crop.value.ratio != null,
                onPressed: () => unawaited(_pickRatio()),
              ),
            if (EditorCropCorners.isOffered(widget.surface))
              EditorCropCorners(
                surface: widget.surface,
                look: widget.look,
                builder: (open) => EditorGlyphButton(
                  glyph: glyphs.corners,
                  label: labels.corners,
                  tokens: tokens,
                  onPressed: open,
                ),
              ),
            Flexible(
              child: TweenAnimationBuilder(
                tween: Tween<double>(end: hasReset ? 1 : 0),
                duration: duration,
                curve: motion.resetCurve,
                builder: (context, share, child) => share == 0
                    ? const SizedBox.shrink()
                    : IgnorePointer(
                        ignoring: !hasReset,
                        child: ExcludeSemantics(
                          excluding: !hasReset,
                          child: Opacity(
                            opacity: share,
                            child: Align(widthFactor: share, child: child),
                          ),
                        ),
                      ),
                child: EditorButton(
                  label: _reset == CropReset.auto ? labels.auto : labels.reset,
                  tokens: tokens,
                  isCapital: tokens.barCapitals,
                  onPressed: crop.reset,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RatioList extends StatelessWidget {
  const _RatioList({required this.crop, required this.look});

  final CropController crop;
  final EditorLook look;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final ratio in crop.ratios)
          EditorButton(
            label: look.labels.nameOfRatio(ratio),
            tokens: look.tokens,
            isOn: crop.isLockedTo(ratio),
            onPressed: () {
              // Once: a second tap would close what is behind the sheet.
              if (ModalRoute.of(context)?.isCurrent ?? false) {
                Navigator.of(context).pop(ratio);
              }
            },
          ),
      ],
    ),
  );
}
