import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/adjust/adjust.dart';
import 'package:mpx_editor/src/cutout/cutout.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/column/column_parts.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_choice.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/editor_slider.dart';
import 'package:mpx_editor/src/skin/window/window_bar.dart';

typedef _Option = ({
  EditorGlyph glyph,
  String label,
  bool isOn,
  VoidCallback onPressed,
});

/// The cutout's controls: the objects to tap over the picture; cutting out
/// where there is one, erasing, restoring and the outline, with a slider for
/// the one that is on; undo and redo in the bar.
class EditorCutoutPanel extends EditModePanel {
  /// Creates the panel.
  const EditorCutoutPanel(this.look);

  static const double _options = 64;
  static const double _gap = 8;

  /// The look.
  final EditorLook look;

  @override
  EditPanelLayout layoutOf(
    BuildContext context,
    EditSurfaceController surface,
  ) {
    final extent = look.tokens.slider.extent + _gap + _options;
    return look.formOf(surface) == EditorForm.window
        ? EditPanelLayout(extent: extent + look.tokens.window.controls.vertical)
        : EditPanelLayout(
            extent: extent,
            margin: const EdgeInsets.all(16),
            fillsColumn: true,
          );
  }

  @override
  Widget buildOverlay(BuildContext context, EditSurfaceController surface) =>
      _Scene(cutout: surface.session.cutout, look: look);

  @override
  Widget? buildActions(BuildContext context, EditSurfaceController surface) {
    // At the foot of a column they are for every tool.
    if (look.formOf(surface) == EditorForm.column || !surface.offersUndo)
      return null;
    final EditorLook(:labels, :tokens, :glyphs) = look;
    final (canUndo, canRedo) = switch (surface.session.value) {
      EditSessionState$Editing(:final canUndo, :final canRedo) => (
        canUndo,
        canRedo,
      ),
      _ => (false, false),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        EditorGlyphButton(
          glyph: glyphs.undo,
          label: labels.undo,
          tokens: tokens,
          onPressed: canUndo ? surface.undo : null,
        ),
        EditorGlyphButton(
          glyph: glyphs.redo,
          label: labels.redo,
          tokens: tokens,
          onPressed: canRedo ? surface.redo : null,
        ),
      ],
    );
  }

  @override
  Widget buildControls(BuildContext context, EditSurfaceController surface) {
    final cutout = surface.session.cutout;
    if (look.formOf(surface) == EditorForm.column) {
      return ListenableBuilder(
        listenable: cutout,
        builder: (context, _) => EditorColumn(
          look: look,
          scrollKey: EditMode.cutout,
          children: [
            SizedBox(
              height: look.tokens.slider.extent,
              child: _buildDetail(cutout),
            ),
            EditorColumnPart(
              look: look,
              child: EditorCells(
                columns: 2,
                children: [
                  for (final (:glyph, :label, :isOn, :onPressed) in _optionsOf(
                    cutout,
                  ))
                    EditorCell(
                      look: look,
                      glyph: glyph,
                      label: label,
                      isOn: isOn,
                      onPressed: onPressed,
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final controls = ListenableBuilder(
      listenable: cutout,
      builder: (context, _) => Column(
        children: [
          SizedBox(
            height: look.tokens.slider.extent,
            child: _buildDetail(cutout),
          ),
          const SizedBox(height: _gap),
          SizedBox(
            height: _options,
            child: EditorStrip(
              children: [
                for (final (:glyph, :label, :isOn, :onPressed) in _optionsOf(
                  cutout,
                ))
                  EditorOption.glyph(
                    look: look,
                    glyph: glyph,
                    label: label,
                    isOn: isOn,
                    width: 84,
                    onPressed: onPressed,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return look.formOf(surface) == EditorForm.window
        ? EditorWindowPlate(
            look: look,
            padding: look.tokens.window.controls,
            child: controls,
          )
        : ColoredBox(color: look.tokens.barFill, child: controls);
  }

  Widget? _buildDetail(CutoutController cutout) {
    final EditorLook(:labels, :tokens) = look;
    final CutoutState(:phase, :brush, :size, :part) = cutout.value;
    if (phase is CutoutPhase$Picking) {
      return EditorWord(
        labels.cutoutHint,
        style: tokens.option.copyWith(color: tokens.foreground),
      );
    }
    if (brush != null) {
      return _Slider(
        key: const ValueKey('size'),
        look: look,
        label: labels.brushSize,
        value: size,
        onChanged: (size, {required isDone}) =>
            cutout.setSize(size, isDone: isDone),
      );
    }
    final outline = part?.outline ?? 0;
    if (outline == 0 && phase is! CutoutPhase$Outlining) return null;
    return _Slider(
      key: const ValueKey('outline'),
      look: look,
      label: labels.outline,
      value: outline,
      least: cutout.policy.leastOutline,
      onChanged: (width, {required isDone}) =>
          cutout.setOutline(width, isDone: isDone),
    );
  }

  List<_Option> _optionsOf(CutoutController cutout) {
    final EditorLook(:labels, :glyphs) = look;
    final CutoutState(:phase, :brush, :part, :isCut, :canPick) = cutout.value;
    final isPicking = phase is CutoutPhase$Picking;
    void hold(MaskMode mode) => cutout.setBrush(brush == mode ? null : mode);
    return [
      if (isPicking)
        (
          glyph: glyphs.close,
          label: labels.cancel,
          isOn: false,
          onPressed: cutout.cancelPick,
        )
      // While the cut runs it is there already, so that the row stands still.
      else if (isCut || phase is CutoutPhase$Cutting)
        (
          glyph: glyphs.undoCut,
          label: labels.undoCut,
          isOn: false,
          onPressed: cutout.removeCut,
        )
      else if (canPick)
        (
          glyph: glyphs.cutout,
          label: labels.cutout,
          isOn: false,
          onPressed: cutout.startPick,
        ),
      (
        glyph: glyphs.erase,
        label: labels.erase,
        isOn: brush == MaskMode.erase,
        onPressed: () => hold(MaskMode.erase),
      ),
      (
        glyph: glyphs.restore,
        label: labels.restore,
        isOn: brush == MaskMode.restore,
        onPressed: () => hold(MaskMode.restore),
      ),
      (
        glyph: glyphs.outline,
        label: labels.outline,
        isOn: (part?.outline ?? 0) > 0,
        onPressed: cutout.toggleOutline,
      ),
    ];
  }
}

/// The objects over the picture, and the tick of the phone when one is
/// tapped.
class _Scene extends StatefulWidget {
  const _Scene({required this.cutout, required this.look});

  final CutoutController cutout;
  final EditorLook look;

  @override
  State<_Scene> createState() => _SceneState();
}

class _SceneState extends State<_Scene> {
  @override
  void initState() {
    super.initState();
    widget.cutout.addEventListener(_onEvent);
  }

  @override
  void didUpdateWidget(_Scene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cutout == widget.cutout) return;
    oldWidget.cutout.removeEventListener(_onEvent);
    widget.cutout.addEventListener(_onEvent);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.cutout.reducesMotion = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void dispose() {
    widget.cutout.removeEventListener(_onEvent);
    super.dispose();
  }

  void _onEvent(CutoutEvent event) {
    if (event is CutoutEvent$Picked) unawaited(HapticFeedback.mediumImpact());
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(
      painter: CutoutScenePainter(
        widget.cutout,
        background: widget.look.tokens.background,
        tokens: widget.look.tokens.cutoutScene,
        isStill: MediaQuery.disableAnimationsOf(context),
      ),
      size: Size.infinite,
    ),
  );
}

/// A slider from [least] to 1 whose thumb comes to the finger. A drag that is
/// taken away puts the value back.
class _Slider extends StatefulWidget {
  const _Slider({
    required this.look,
    required this.label,
    required this.value,
    required this.onChanged,
    this.least = 0,
    super.key,
  });

  final EditorLook look;
  final String label;
  final double value;
  final double least;
  final void Function(double value, {required bool isDone}) onChanged;

  @override
  State<_Slider> createState() => _SliderState();
}

class _SliderState extends State<_Slider> {
  AdjustTrack? _track;
  int? _held;
  double _before = 0;
  double _last = 0;

  double _valueAt(double position) {
    final AdjustTrack(:start, :end) = _track!;
    final share = start == end ? 0 : (position - start) / (end - start);
    return widget.least + (1 - widget.least) * share.clamp(0.0, 1.0);
  }

  double get _share =>
      ((widget.value - widget.least) / (1 - widget.least)).clamp(0, 1);

  void _moveTo(double position) {
    _last = _valueAt(position);
    widget.onChanged(_last, isDone: false);
  }

  void _end(double value) {
    _held = null;
    widget.onChanged(value, isDone: true);
  }

  @override
  Widget build(BuildContext context) => EditorSlider(
    look: widget.look,
    label: widget.label,
    number: (_share * 100).round(),
    grip: AdjustGrip.jump,
    hasReadout: false,
    hasSign: false,
    thumbOf: (track) => track.start + (track.end - track.start) * _share,
    onDown: (pointer, position, track) {
      if (_held != null) return false;
      _held = pointer;
      _track = track;
      _before = widget.value;
      _moveTo(position);
      return true;
    },
    onMove: (pointer, position) {
      if (pointer == _held) _moveTo(position);
    },
    onUp: (pointer) {
      if (pointer == _held) _end(_last);
    },
    onCancel: (pointer) {
      if (pointer == _held) _end(_before);
    },
    onStep: (direction) => _end(
      (widget.value + direction * (1 - widget.least) / 10).clamp(
        widget.least,
        1,
      ),
    ),
  );
}
