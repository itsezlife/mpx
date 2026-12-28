import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/adjust/adjust.dart';
import 'package:mpx_editor/src/canvas/canvas.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/column/column_parts.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_choice.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/editor_slider.dart';
import 'package:mpx_editor/src/skin/window/window_bar.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// The colour tools' controls: the tabs in the bar, and above it the sliders
/// with the tints, the shapes of the blur, or the channels of the curves.
class EditorColourPanel extends EditModePanel {
  /// Creates the panel.
  const EditorColourPanel(this.look);

  static const double _extent = 138;
  static const double _margin = 14;
  static const double _tab = 56;
  static const double _narrowTab = 48;
  // From here on the wide tabs leave the words beside them their room.
  static const double _roomy = 360;

  /// The look.
  final EditorLook look;

  @override
  EditPanelLayout layoutOf(
    BuildContext context,
    EditSurfaceController surface,
  ) => look.formOf(surface) == EditorForm.window
      ? EditPanelLayout(extent: _extent + look.tokens.window.controls.vertical)
      : const EditPanelLayout(
          extent: _extent,
          margin: EdgeInsets.all(_margin),
          fillsColumn: true,
        );

  @override
  Widget buildOverlay(BuildContext context, EditSurfaceController surface) {
    final adjust = surface.session.adjust;
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: adjust,
        builder: (context, child) => AnimatedOpacity(
          opacity: adjust.value.overlaysHidden ? 0 : 1,
          duration: look.motion.overlay,
          child: child,
        ),
        // The bars let what is behind them through: not under them.
        child: ClipRect(
          clipper: _AboveControls(surface.canvas!.view),
          child: CustomPaint(
            painter: AdjustScenePainter(
              surface.colours!,
              textStyle: DefaultTextStyle.of(context).style,
              tokens: look.tokens.adjustScene,
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }

  @override
  Widget? buildActions(BuildContext context, EditSurfaceController surface) {
    // The column has the tabs with the rest.
    if (look.formOf(surface) == EditorForm.column) return null;
    final adjust = surface.session.adjust;
    final width = MediaQuery.sizeOf(context).width;
    return ListenableBuilder(
      listenable: adjust,
      builder: (context, _) {
        final sections = adjust.sections;
        return EditorStrip(
          children: [
            if (sections.length > 1)
              for (final section in sections)
                EditorGlyphButton(
                  glyph: _glyphOf(section.first, look),
                  label: _nameOf(section.first, look),
                  tokens: look.tokens,
                  width: width < _roomy || sections.length > 3
                      ? _narrowTab
                      : _tab,
                  isOn: section.contains(adjust.value.section),
                  onPressed: () => adjust.open(section.first),
                ),
          ],
        );
      },
    );
  }

  static EditorGlyph _glyphOf(AdjustSection section, EditorLook look) =>
      switch (section) {
        AdjustSection.tools => look.glyphs.adjust,
        AdjustSection.tints => look.glyphs.tints,
        AdjustSection.blur => look.glyphs.blur,
        AdjustSection.curves => look.glyphs.curves,
      };

  static String _nameOf(AdjustSection section, EditorLook look) =>
      switch (section) {
        AdjustSection.tools => look.labels.adjust,
        AdjustSection.tints => look.labels.tints,
        AdjustSection.blur => look.labels.blur,
        AdjustSection.curves => look.labels.curves,
      };

  @override
  Widget buildControls(BuildContext context, EditSurfaceController surface) {
    final form = look.formOf(surface);
    final controls = _Controls(
      adjust: surface.session.adjust,
      look: look,
      isColumn: form == EditorForm.column,
      // On a plate of their own, or that of the column.
      fill: form == EditorForm.phone
          ? look.tokens.background
          : const Color(0x00000000),
      isWeb: surface.session.policy.environment.platform == EditPlatform.web,
    );
    return form == EditorForm.window
        ? EditorWindowPlate(
            look: look,
            padding: look.tokens.window.controls,
            child: controls,
          )
        : controls;
  }
}

/// From the top to where the controls begin.
class _AboveControls extends CustomClipper<Rect> {
  const _AboveControls(this.view) : super(reclip: view);

  final ValueListenable<CanvasView?> view;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    0,
    0,
    size.width,
    (view.value?.area.bottom ?? size.height) + EditorColourPanel._margin,
  );

  @override
  bool shouldReclip(_AboveControls oldClipper) => oldClipper.view != view;
}

class _Controls extends StatefulWidget {
  const _Controls({
    required this.adjust,
    required this.look,
    required this.isColumn,
    required this.fill,
    required this.isWeb,
  });

  final AdjustController adjust;
  final EditorLook look;

  // In the column of a wide window.
  final bool isColumn;
  final Color fill;
  final bool isWeb;

  @override
  State<_Controls> createState() => _ControlsState();
}

class _ControlsState extends State<_Controls> {
  // Three rows, and room under them.
  static const double _list = 120;

  @override
  void initState() {
    super.initState();
    widget.adjust.addEventListener(_onEvent);
  }

  @override
  void didUpdateWidget(_Controls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.adjust == widget.adjust) return;
    oldWidget.adjust.removeEventListener(_onEvent);
    widget.adjust.addEventListener(_onEvent);
  }

  @override
  void dispose() {
    widget.adjust.removeEventListener(_onEvent);
    super.dispose();
  }

  void _onEvent(AdjustEvent event) {
    if (event is AdjustEvent$Notch) unawaited(HapticFeedback.selectionClick());
  }

  Widget _slider(AdjustSlider slider, String label) => _AdjustRow(
    adjust: widget.adjust,
    slider: slider,
    label: label,
    look: widget.look,
  );

  Widget _buildColumn(AdjustState state) {
    final _Controls(:adjust, :look) = widget;
    final sections = adjust.sections;
    final tab = _tabOf(state);
    return EditorColumn(
      look: look,
      scrollKey: tab.firstOrNull,
      tabs: sections.length < 2
          ? null
          : EditorTabs(
              look: look,
              tabs: [
                for (final section in sections)
                  (
                    label: EditorColourPanel._nameOf(section.first, look),
                    glyph: EditorColourPanel._glyphOf(section.first, look),
                    isOn: section.contains(state.section),
                    onPressed: () => adjust.open(section.first),
                  ),
              ],
            ),
      children: switch (state.section) {
        AdjustSection.tools || AdjustSection.tints => _rowsOf(state),
        AdjustSection.blur => [_buildBlur(state)],
        AdjustSection.curves => [
          SizedBox(height: 60, child: _channelsOf(state)),
        ],
      },
    );
  }

  Set<AdjustSection> _tabOf(AdjustState state) => widget.adjust.sections
      .firstWhere((tab) => tab.contains(state.section), orElse: () => const {});

  List<Widget> _rowsOf(AdjustState state) {
    final _Controls(:adjust, :look, :isWeb) = widget;
    final labels = look.labels;
    final tab = _tabOf(state);
    return [
      if (tab.contains(AdjustSection.tools))
        for (final tool in adjust.tools)
          _slider(
            AdjustSlider.tool(tool),
            isWeb && tool == AdjustTool.exposure
                ? labels.brightness
                : labels.nameOfAdjust(tool),
          ),
      if (tab.contains(AdjustSection.tints))
        for (final range in AdjustTintRange.values) ...[
          _Tint(adjust: adjust, range: range, look: look),
          if (adjust.policy.hasTintIntensity && state.tints.containsKey(range))
            _slider(AdjustSlider.tint(range), labels.intensity),
        ],
    ];
  }

  Widget _buildLists(AdjustState state) => Align(
    alignment: Alignment.topCenter,
    child: SizedBox(
      height: _list,
      child: ListView(
        // Each tab stays where it was scrolled to.
        key: PageStorageKey(_tabOf(state).firstOrNull),
        padding: EdgeInsets.zero,
        children: _rowsOf(state),
      ),
    ),
  );

  Widget _buildBlur(AdjustState state) {
    final _Controls(:adjust, :look) = widget;
    return Column(
      children: [
        SizedBox(
          height: look.tokens.slider.extent,
          child: adjust.policy.hasBlurIntensity && state.blur != null
              ? _slider(const AdjustSlider.blur(), look.labels.intensity)
              : null,
        ),
        _Options(
          children: [
            for (final shape in [null, ...RegionalBlurShape.values])
              EditorOption.glyph(
                look: look,
                glyph: look.glyphs.ofBlur(shape),
                label: look.labels.nameOfBlur(shape),
                isOn: state.blur?.shape == shape,
                onPressed: () => adjust.pickBlur(shape),
              ),
          ],
        ),
      ],
    );
  }

  static Color _colourOf(CurveChannel channel, Color foreground) =>
      switch (channel) {
        CurveChannel.all => foreground,
        CurveChannel.red => const Color(0xFFE64D4D),
        CurveChannel.green => const Color(0xFF5ABB5F),
        CurveChannel.blue => const Color(0xFF3DADEE),
      };

  Widget _buildCurves(AdjustState state) => Padding(
    padding: EdgeInsets.only(top: widget.look.tokens.slider.extent),
    child: _channelsOf(state),
  );

  Widget _channelsOf(AdjustState state) {
    final _Controls(:adjust, :look) = widget;
    return _Options(
      children: [
        for (final channel in CurveChannel.values)
          EditorOption.radio(
            look: look,
            color: _colourOf(channel, look.tokens.foreground),
            label: look.labels.nameOfCurve(channel),
            isOn: state.channel == channel,
            onPressed: () => adjust.pickChannel(channel),
          ),
      ],
    );
  }

  // Opaque where it lies over the picture's place: one that is zoomed in
  // passes under it.
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: widget.fill,
    child: ValueListenableBuilder(
      valueListenable: widget.adjust,
      builder: (context, state, _) => switch (state.section) {
        _ when widget.isColumn => _buildColumn(state),
        AdjustSection.tools || AdjustSection.tints => _buildLists(state),
        AdjustSection.blur => _buildBlur(state),
        AdjustSection.curves => _buildCurves(state),
      },
    ),
  );
}

/// Choices side by side in the middle, narrower where there is no room.
class _Options extends StatelessWidget {
  const _Options({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [for (final child in children) Flexible(child: child)],
  );
}

/// The row of one slider of the colour tools.
class _AdjustRow extends StatelessWidget {
  const _AdjustRow({
    required this.adjust,
    required this.slider,
    required this.label,
    required this.look,
  });

  final AdjustController adjust;
  final AdjustSlider slider;
  final String label;
  final EditorLook look;

  // A tenth, through the engine's own hold, so that it is one step and obeys
  // what a finger does.
  void _step(int direction) {
    const pointer = -2;
    const track = AdjustTrack(start: 0, end: 1000);
    final from = adjust.thumbOf(slider, track);
    if (!adjust.sliderDown(pointer, slider, from, track: track)) return;
    adjust
      ..pointerMove(pointer, from + direction * (slider.signed ? 50 : 100))
      ..pointerUp(pointer);
  }

  @override
  Widget build(BuildContext context) => EditorSlider(
    look: look,
    label: label,
    number: adjust.numberOf(slider),
    isSigned: slider.signed,
    grip: adjust.policy.grip,
    hasReadout: adjust.policy.readout != null,
    isReadout: adjust.value.readout == slider,
    thumbOf: (track) => adjust.thumbOf(slider, track),
    onDown: (pointer, position, track) =>
        adjust.sliderDown(pointer, slider, position, track: track),
    onMove: adjust.pointerMove,
    onUp: adjust.pointerUp,
    onCancel: adjust.pointerCancel,
    onDoubleTap: adjust.policy.doubleTapResets
        ? () => adjust.doubleTap(slider)
        : null,
    largest: adjust.policy.scale.numberOf(1, slider),
    onStep: _step,
  );
}

/// The colours for the dark or the light areas, and none.
class _Tint extends StatelessWidget {
  const _Tint({required this.adjust, required this.range, required this.look});

  final AdjustController adjust;
  final AdjustTintRange range;
  final EditorLook look;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels, :colours) = look;
    final slider = tokens.slider;
    final name = labels.nameOfTint(range);
    final chosen = adjust.value.tints[range]?.color;
    return SizedBox(
      height: slider.extent,
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            SizedBox(
              width: EditorSlider.nameWidthOf(
                context,
                slider,
                constraints.maxWidth,
              ),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 6),
                child: EditorWord(
                  name,
                  alignment: AlignmentDirectional.centerEnd,
                  style: tokens.small.copyWith(color: tokens.foreground),
                ),
              ),
            ),
            SizedBox(width: slider.gap),
            for (final colour in [null, ...?adjust.policy.swatches[range]])
              Expanded(
                child: EditorPress(
                  label:
                      '$name, '
                      '${colour == null ? labels.none : colours.nameOf(colour)}',
                  isSelected: colour == chosen,
                  shape: const EditorPressShape.circle(20),
                  onPressed: () => adjust.pickTint(range, colour),
                  child: SizedBox(
                    height: slider.extent,
                    child: Center(
                      child: EditorRadio(
                        look: look,
                        color: colour == null
                            ? tokens.foreground
                            : Color(colour.argb),
                        isOn: colour == chosen,
                      ),
                    ),
                  ),
                ),
              ),
            SizedBox(width: slider.end),
          ],
        ),
      ),
    );
  }
}
