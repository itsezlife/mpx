import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor_example/drawn_photo.dart';

/// A store that lasts as long as the app; a host keeps it on the device.
final class _Memory implements EditorMemory {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;
}

/// The paint alone, with the colour tools: brushes, shapes, the picker and the
/// eyedropper, as each platform has them.
class PaintPage extends StatefulWidget {
  const PaintPage({super.key});

  @override
  State<PaintPage> createState() => _PaintPageState();
}

class _PaintPageState extends State<PaintPage> {
  static final EditorMemory _memory = _Memory();

  final ColorPalette _palette = ColorPalette(memory: ColorMemory(_memory));
  final List<PaintPart?> _steps = [null];
  ui.Image? _photo;
  EditPreview? _preview;
  PaintController? _paint;
  EditCanvasController? _canvas;
  EditPlatform? _platform;
  ColorSamples? _samples;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _canvas?.dispose();
    _paint?.dispose();
    _preview?.dispose();
    _photo?.dispose();
    _palette.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final photo = await DrawnPhoto.image();
    final preview = await EditPreview.load(
      EditSource.image(photo),
      maxSide: photo.width,
    );
    if (!mounted) {
      preview.dispose();
      return photo.dispose();
    }
    setState(() {
      _photo = photo;
      _preview = preview;
      _start();
    });
  }

  void _start() {
    final preview = _preview!;
    final platform = _platform;
    final paint = PaintController(
      source: preview.sourceSize,
      paint: _steps.last,
      memory: _memory,
      environment: platform == null
          ? null
          : EditEnvironment(
              platform: platform,
              width: EditWidthClass.narrow,
              input: EditInputClass.pointer,
            ),
    );
    paint
      ..addListener(
        () => preview.recipe = EditRecipe(
          source: RecipeSource(preview.sourceSize),
          paint: paint.value.paint,
        ),
      )
      ..addEventListener((event) {
        if (event case PaintEvent$Step(:final paint)) _steps.add(paint);
      });
    _paint = paint;
    _canvas = EditCanvasController(frame: preview.frame, tool: paint);
  }

  void _setPlatform(EditPlatform? platform) {
    final (paint, canvas) = (_paint, _canvas);
    setState(() {
      _platform = platform;
      _start();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      canvas?.dispose();
      paint?.dispose();
    });
  }

  void _undo() {
    if (_steps.length < 2 || !_paint!.value.isReady) return;
    _steps.removeLast();
    _paint!.restore(_steps.last);
  }

  Future<void> _pickColor() async {
    final paint = _paint!;
    final pick = await ColorPickerSheet.show(
      context,
      color: paint.value.tool.color,
      onChanged: (color) => paint.setColor(color, isDone: false),
    );
    switch (pick) {
      case ColorPick$Color(:final color):
        _take(color);
      case ColorPick$Eyedropper():
        final samples = await EditCanvas.samplesOf(
          controller: _canvas!,
          preview: _preview!,
        );
        if (mounted) setState(() => _samples = samples);
      case null:
    }
  }

  void _take(EditColor color) {
    _paint!.setColor(color);
    _palette.take(color);
  }

  @override
  Widget build(BuildContext context) {
    final (paint, canvas, preview) = (_paint, _canvas, _preview);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Paint alone'),
        actions: [
          DropdownButton<EditPlatform?>(
            value: _platform,
            onChanged: preview == null ? null : _setPlatform,
            items: [
              const DropdownMenuItem(child: Text('This platform')),
              for (final platform in EditPlatform.values)
                DropdownMenuItem(value: platform, child: Text(platform.name)),
            ],
          ),
          TextButton(onPressed: _undo, child: const Text('Undo')),
        ],
      ),
      body: paint == null || canvas == null || preview == null
          ? const Center(child: CircularProgressIndicator())
          : CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape):
                    paint.disarmShape,
              },
              child: Focus(
                autofocus: true,
                child: Column(
                  children: [
                    Expanded(
                      child: EditCanvas(
                        controller: canvas,
                        preview: preview,
                        overlay: switch (_samples) {
                          final samples? => Eyedropper(
                            samples: samples,
                            onDone: (color) {
                              setState(() => _samples = null);
                              if (color != null) _take(color);
                            },
                          ),
                          null => IgnorePointer(
                            child: CustomPaint(painter: _MarksPainter(paint)),
                          ),
                        },
                      ),
                    ),
                    _Controls(
                      paint: paint,
                      palette: _palette,
                      onPickColor: _pickColor,
                      onColor: _take,
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// A host's own handles and guide lines.
class _MarksPainter extends CustomPainter {
  _MarksPainter(this.paintController)
    : super(
        repaint: Listenable.merge([
          paintController.handles,
          paintController.guides,
        ]),
      );

  final PaintController paintController;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = Colors.yellowAccent
      ..strokeWidth = 1;
    for (final PaintGuideLine(:from, :to) in paintController.guides.value) {
      canvas.drawLine(from, to, line);
    }
    for (final place in paintController.handles.value.values) {
      canvas
        ..drawCircle(place, 6, Paint()..color = Colors.white)
        ..drawCircle(place, 4, Paint()..color = Colors.blue);
    }
  }

  @override
  bool shouldRepaint(_MarksPainter oldDelegate) =>
      oldDelegate.paintController != paintController;
}

/// A host's own buttons over the controllers.
class _Controls extends StatelessWidget {
  const _Controls({
    required this.paint,
    required this.palette,
    required this.onPickColor,
    required this.onColor,
  });

  final PaintController paint;
  final ColorPalette palette;
  final VoidCallback onPickColor;
  final ValueChanged<EditColor> onColor;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ValueListenableBuilder(
      valueListenable: paint,
      builder: (context, state, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Slider(
            value: state.tool.size,
            onChanged: (size) => paint.setSize(size, isDone: false),
            onChangeEnd: paint.setSize,
          ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (final brush in paint.brushes)
                ChoiceChip(
                  label: Text(brush.name),
                  selected: brush == state.brush,
                  onSelected: (_) => paint.setBrush(brush),
                ),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (final kind in PaintShapeKind.values)
                ChoiceChip(
                  label: Text(kind.name),
                  selected: kind == state.armed,
                  onSelected: (_) => paint.chooseShape(kind),
                ),
              if (state.shape != null) ...[
                TextButton(
                  onPressed: paint.duplicateShape,
                  child: const Text('Duplicate'),
                ),
                TextButton(
                  onPressed: paint.removeShape,
                  child: const Text('Remove'),
                ),
              ],
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ColorLine(
                palette: palette,
                color: state.tool.color,
                onPicked: onColor,
              ),
              IconButton(
                onPressed: onPickColor,
                icon: const Icon(Icons.palette_outlined),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
