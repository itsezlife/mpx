import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/adjust/adjust.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// The colour tools' controls, plain for now: the tabs in the bar, a list of
/// sliders, the shapes of the blur and the channels of the curves.
class EditorColourPanel extends EditModePanel {
  /// Creates the panel.
  const EditorColourPanel(this.look);

  /// The look.
  final EditorLook look;

  @override
  EditPanelLayout layoutOf(
    BuildContext context,
    EditSurfaceController surface,
  ) => const EditPanelLayout(
    extent: 160,
    margin: EdgeInsets.fromLTRB(12, 12, 12, 12),
  );

  @override
  Widget buildOverlay(BuildContext context, EditSurfaceController surface) =>
      IgnorePointer(
        child: CustomPaint(
          painter: _ScenePainter(surface.colours!, look.tokens.foreground),
          size: Size.infinite,
        ),
      );

  @override
  Widget buildActions(BuildContext context, EditSurfaceController surface) {
    final adjust = surface.session.adjust;
    final EditorLook(:labels, :tokens) = look;
    return ListenableBuilder(
      listenable: adjust,
      builder: (context, _) => EditorStrip(
        children: [
          if (adjust.sections case final sections when sections.length > 1)
            for (final section in sections)
              EditorButton(
                label: switch (section.first) {
                  AdjustSection.tools => labels.adjust,
                  AdjustSection.tints => labels.tints,
                  AdjustSection.blur => labels.blur,
                  AdjustSection.curves => labels.curves,
                },
                tokens: tokens,
                isOn: section.contains(adjust.value.section),
                onPressed: () => adjust.open(section.first),
              ),
        ],
      ),
    );
  }

  Set<AdjustSection> _tab(AdjustController adjust) =>
      adjust.sections.firstWhere((tab) => tab.contains(adjust.value.section));

  @override
  Widget buildControls(BuildContext context, EditSurfaceController surface) {
    final adjust = surface.session.adjust;
    final EditorLook(:labels, :tokens) = look;
    return ColoredBox(
      color: tokens.barFill,
      child: ListenableBuilder(
        listenable: adjust,
        builder: (context, _) => switch (adjust.value.section) {
          AdjustSection.tools || AdjustSection.tints => ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              if (_tab(adjust).contains(AdjustSection.tools))
                for (final tool in adjust.tools)
                  _Slider(adjust: adjust, tool: tool, look: look),
              if (_tab(adjust).contains(AdjustSection.tints))
                for (final range in AdjustTintRange.values)
                  _Tint(adjust: adjust, range: range, look: look),
            ],
          ),
          AdjustSection.blur => EditorStrip(
            children: [
              EditorButton(
                label: labels.reset,
                tokens: tokens,
                isOn: adjust.value.blur == null,
                onPressed: () => adjust.pickBlur(null),
              ),
              for (final shape in RegionalBlurShape.values)
                EditorButton(
                  label: shape.name,
                  tokens: tokens,
                  isOn: adjust.value.blur?.shape == shape,
                  onPressed: () => adjust.pickBlur(shape),
                ),
            ],
          ),
          AdjustSection.curves => EditorStrip(
            children: [
              for (final channel in CurveChannel.values)
                EditorButton(
                  label: channel.name,
                  tokens: tokens,
                  isOn: adjust.value.channel == channel,
                  onPressed: () => adjust.pickChannel(channel),
                ),
            ],
          ),
        },
      ),
    );
  }
}

class _Slider extends StatelessWidget {
  const _Slider({required this.adjust, required this.tool, required this.look});

  static const double _extent = 40;
  static const double _name = 128;

  final AdjustController adjust;
  final AdjustTool tool;
  final EditorLook look;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final slider = AdjustSlider.tool(tool);
      final track = AdjustTrack(
        start: _name + 12,
        end: constraints.maxWidth - 28,
        thumb: 16,
      );
      final style = DefaultTextStyle.of(
        context,
      ).style.copyWith(color: look.tokens.foreground, fontSize: 13);
      return Listener(
        onPointerCancel: (event) => adjust.pointerCancel(event.pointer),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // One number: the engine holds one slider at a time.
          onHorizontalDragStart: (details) => adjust.sliderDown(
            -1,
            slider,
            details.localPosition.dx,
            track: track,
          ),
          onHorizontalDragUpdate: (details) =>
              adjust.pointerMove(-1, details.localPosition.dx),
          onHorizontalDragEnd: (_) => adjust.pointerUp(-1),
          onHorizontalDragCancel: () => adjust.pointerCancel(-1),
          onDoubleTap: () => adjust.doubleTap(slider),
          child: SizedBox(
            height: _extent,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  left: 16,
                  top: 0,
                  bottom: 0,
                  child: Row(
                    children: [
                      SizedBox(
                        width: _name - 48,
                        child: Text(
                          tool.name,
                          style: style,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.fade,
                        ),
                      ),
                      Text(
                        '${adjust.numberOf(slider)}',
                        style: style.copyWith(color: look.tokens.accent),
                      ),
                    ],
                  ),
                ),
                CustomPaint(
                  painter: _SliderPainter(
                    track: track,
                    zero: track.positionOf(0, slider),
                    thumb: adjust.thumbOf(slider, track),
                    foreground: look.tokens.foreground,
                    accent: look.tokens.accent,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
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
    final chosen = adjust.value.tints[range]?.color;
    return EditorStrip(
      children: [
        EditorButton(
          label: range.name,
          tokens: look.tokens,
          isOn: chosen == null,
          onPressed: () => adjust.pickTint(range, null),
        ),
        for (final colour in adjust.policy.swatches[range] ?? <EditColor>[])
          EditorPress(
            label: look.colours.nameOf(colour),
            isSelected: colour == chosen,
            onPressed: () => adjust.pickTint(range, colour),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(colour.argb),
                  border: colour == chosen
                      ? Border.all(color: look.tokens.accent, width: 3)
                      : null,
                ),
                child: const SizedBox.square(dimension: 24),
              ),
            ),
          ),
      ],
    );
  }
}

class _SliderPainter extends CustomPainter {
  const _SliderPainter({
    required this.track,
    required this.zero,
    required this.thumb,
    required this.foreground,
    required this.accent,
  });

  final AdjustTrack track;
  final double zero;
  final double thumb;
  final Color foreground;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final line = Paint()
      ..strokeWidth = 2
      ..color = foreground.withValues(alpha: 0.3);
    canvas
      ..drawLine(Offset(track.start, y), Offset(track.end, y), line)
      ..drawLine(Offset(zero, y), Offset(thumb, y), line..color = accent)
      ..drawCircle(
        Offset(thumb, y),
        track.thumb / 2,
        Paint()..color = foreground,
      );
  }

  @override
  bool shouldRepaint(_SliderPainter oldDelegate) =>
      oldDelegate.thumb != thumb ||
      oldDelegate.zero != zero ||
      oldDelegate.track != track ||
      oldDelegate.foreground != foreground ||
      oldDelegate.accent != accent;
}

/// Lines for the region of the blur and for the open curve.
class _ScenePainter extends CustomPainter {
  _ScenePainter(this.canvasTool, this.color) : super(repaint: canvasTool.scene);

  final AdjustCanvas canvasTool;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    switch (canvasTool.scene.value) {
      case null:
        break;
      case AdjustScene$Blur(
        :final shape,
        :final center,
        :final across,
        :final inner,
        :final outer,
      ):
        for (final reach in [inner, outer]) {
          if (shape == RegionalBlurShape.radial) {
            canvas.drawCircle(center, reach, paint);
            continue;
          }
          final along = Offset(-across.dy, across.dx) * size.longestSide;
          for (final side in [-reach, reach]) {
            final at = center + across * side;
            canvas.drawLine(at - along, at + along, paint);
          }
        }
        canvas.drawCircle(center, 4, Paint()..color = color);
      case AdjustScene$Curves(:final area, :final curves, :final channel):
        final table = ToneCurveTable.of(curves);
        const steps = 64;
        Offset at(int step) => Offset(
          area.left + area.width * step / steps,
          area.bottom - area.height * table.valueOf(channel, step / steps),
        );
        final start = at(0);
        final path = Path()..moveTo(start.dx, start.dy);
        for (var step = 1; step <= steps; step++) {
          final point = at(step);
          path.lineTo(point.dx, point.dy);
        }
        canvas
          ..drawRect(area, Paint()..color = const Color(0x33000000))
          ..drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_ScenePainter oldDelegate) =>
      oldDelegate.canvasTool != canvasTool || oldDelegate.color != color;
}
