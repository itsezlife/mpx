import 'package:flutter/material.dart';
import 'package:mpx_editor/src/crop/crop.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';

/// The crop's controls, plain for now: the frame over the picture, a strip
/// to drag for the angle, and buttons.
class EditorCropPanel extends EditModePanel {
  /// Creates the panel.
  const EditorCropPanel(this.look);

  /// The look.
  final EditorLook look;

  @override
  EditPanelLayout layoutOf(
    BuildContext context,
    EditSurfaceController surface,
  ) => EditPanelLayout(extent: surface.session.crop.hasWheel ? 56 : 0);

  @override
  Widget buildOverlay(BuildContext context, EditSurfaceController surface) =>
      IgnorePointer(
        child: CustomPaint(
          painter: CropFramePainter(surface.session.crop),
          size: Size.infinite,
        ),
      );

  @override
  Widget? buildControls(BuildContext context, EditSurfaceController surface) =>
      surface.session.crop.hasWheel
      ? _Wheel(crop: surface.session.crop, look: look)
      : null;

  @override
  Widget buildActions(BuildContext context, EditSurfaceController surface) =>
      EditorCropActions(surface: surface, look: look);
}

/// The crop's buttons, in its own bar and, where the frame is always there,
/// among the tools.
class EditorCropActions extends StatelessWidget {
  /// The buttons of [surface].
  const EditorCropActions({
    required this.surface,
    required this.look,
    super.key,
  });

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels) = look;
    final crop = surface.session.crop;
    final tools = surface.session.brief.tools;
    return ListenableBuilder(
      listenable: crop,
      builder: (context, _) => EditorStrip(
        children: [
          if (tools.contains(EditTool.turn))
            EditorButton(
              label: labels.turn,
              tokens: tokens,
              onPressed: crop.turn,
            ),
          if (tools.contains(EditTool.mirror))
            EditorButton(
              label: labels.mirror,
              tokens: tokens,
              onPressed: crop.mirror,
            ),
          if (tools.contains(EditTool.ratios) && crop.ratios.length > 1)
            EditorButton(
              label: labels.ratios,
              tokens: tokens,
              isAccented: crop.value.ratio != null,
              onPressed: () => surface.popups
                  .show<CropRatio>(
                    (context, close) =>
                        _RatioList(crop: crop, look: look, onPick: close),
                    barrier: const Color(0x66000000),
                  )
                  .then((ratio) {
                    if (ratio != null) crop.setRatio(ratio);
                  }),
            ),
          if (crop.value.reset != CropReset.none)
            EditorButton(
              label: labels.reset,
              tokens: tokens,
              onPressed: crop.reset,
            ),
        ],
      ),
    );
  }
}

class _Wheel extends StatelessWidget {
  const _Wheel({required this.crop, required this.look});

  final CropController crop;
  final EditorLook look;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onHorizontalDragStart: (_) => crop.startWheel(),
    onHorizontalDragUpdate: (details) => crop.moveWheel(details.delta.dx),
    onHorizontalDragEnd: (_) => crop.endWheel(),
    onHorizontalDragCancel: crop.endWheel,
    child: ValueListenableBuilder(
      valueListenable: crop,
      builder: (context, state, _) => Semantics(
        label: look.labels.wheel,
        value: '${state.angle.degrees.toStringAsFixed(1)}°',
        child: ExcludeSemantics(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${state.angle.degrees.toStringAsFixed(1)}°',
                style: DefaultTextStyle.of(
                  context,
                ).style.copyWith(color: look.tokens.foreground),
              ),
              const SizedBox(height: 4),
              CustomPaint(
                painter: _TicksPainter(
                  degrees: state.angle.degrees,
                  color: look.tokens.foreground,
                  accent: look.tokens.accent,
                ),
                size: const Size(double.infinity, 20),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _TicksPainter extends CustomPainter {
  const _TicksPainter({
    required this.degrees,
    required this.color,
    required this.accent,
  });

  static const double _step = 10;

  final double degrees;
  final Color color;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.width / 2;
    final paint = Paint()
      ..color = color.withValues(alpha: 0.5)
      ..strokeWidth = 1;
    final first = -(center / _step).ceil();
    final shift = -degrees * 4 % _step;
    for (var index = first; index <= -first; index++) {
      final x = center + index * _step + shift;
      canvas.drawLine(Offset(x, 6), Offset(x, size.height), paint);
    }
    canvas.drawLine(
      Offset(center, 0),
      Offset(center, size.height),
      Paint()
        ..color = accent
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_TicksPainter oldDelegate) =>
      oldDelegate.degrees != degrees ||
      oldDelegate.color != color ||
      oldDelegate.accent != accent;
}

class _RatioList extends StatelessWidget {
  const _RatioList({
    required this.crop,
    required this.look,
    required this.onPick,
  });

  final CropController crop;
  final EditorLook look;
  final void Function([CropRatio? ratio]) onPick;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      child: Material(
        color: look.tokens.prompt,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          child: IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final ratio in crop.ratios)
                  EditorButton(
                    label: switch (ratio) {
                      CropRatio$Free() => look.labels.ratioFree,
                      CropRatio$Original() => look.labels.ratioOriginal,
                      CropRatio$Of(width: 1, height: 1) =>
                        look.labels.ratioSquare,
                      CropRatio$Of(:final width, :final height) =>
                        '$width:$height',
                    },
                    tokens: look.tokens,
                    padding: 32,
                    isOn: crop.isLockedTo(ratio),
                    onPressed: () => onPick(ratio),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
