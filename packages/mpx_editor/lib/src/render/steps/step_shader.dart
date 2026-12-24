import 'dart:ui' as ui;

import 'package:mpx_editor/src/render/edit_render_failed.dart';

/// A fragment shader of this package, as a step draws with it: loaded once
/// for all pictures, with its numbers and images set for each draw.
final class StepShader {
  /// The shader `lib/shaders/<name>.frag`.
  StepShader(this.name);

  // By name: from the second picture on, a tool's first change shows at once.
  static final Map<String, ui.FragmentProgram> _programs = {};

  /// The shader's file name, without its ending.
  final String name;

  ui.FragmentShader? _shader;

  /// Loads those of [shaders] that are not yet; null when all are, as a
  /// step's `prepare` returns it.
  static Future<void>? loadAll(Iterable<StepShader> shaders) {
    final missing = [
      for (final shader in shaders)
        if (!_programs.containsKey(shader.name)) shader._load(),
    ];
    return missing.isEmpty ? null : Future.wait(missing);
  }

  /// Loads the shader; null when it is loaded.
  Future<void>? load() => loadAll([this]);

  Future<void> _load() async {
    try {
      _programs[name] = await ui.FragmentProgram.fromAsset(
        'packages/mpx_editor/shaders/$name.frag',
      );
    } on Object catch (error, stackTrace) {
      Error.throwWithStackTrace(
        EditRenderFailed(
          EditRenderFailed.notDrawn,
          detail: '$name.frag',
          cause: error,
        ),
        stackTrace,
      );
    }
  }

  /// Covers [rect] with what the shader gives for [floats], its uniforms in
  /// their order, and [images], its samplers in theirs: smooth when enlarged
  /// or reduced, or exact for a table and for pixel on pixel.
  void draw(
    ui.Canvas canvas,
    ui.Rect rect, {
    required List<double> floats,
    required List<(ui.Image, ui.FilterQuality)> images,
  }) {
    final shader = _shader ??= _programs[name]!.fragmentShader();
    for (final (index, value) in floats.indexed) {
      shader.setFloat(index, value);
    }
    for (final (index, (image, quality)) in images.indexed) {
      shader.setImageSampler(index, image, filterQuality: quality);
    }
    canvas
      ..drawRect(rect, ui.Paint()..shader = shader)
      // Draws nothing, and must stay: a canvas compares each shader with the
      // one before it, and with Skia two that hold images of `toImageSync`
      // must not be compared. See `RenderScope.paintImage`.
      ..drawRect(
        const ui.Rect.fromLTWH(0, 0, 1, 1),
        ui.Paint()..color = const ui.Color(0x00000000),
      );
  }

  /// Lets this step's use of the shader go; the program stays.
  void dispose() {
    _shader?.dispose();
    _shader = null;
  }
}
