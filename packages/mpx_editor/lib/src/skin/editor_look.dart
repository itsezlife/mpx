import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/color/color.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/draw/draw_look.dart';
import 'package:mpx_editor/src/skin/editor_glyphs.dart';
import 'package:mpx_editor/src/skin/editor_labels.dart';
import 'package:mpx_editor/src/skin/editor_motion.dart';
import 'package:mpx_editor/src/skin/editor_tokens.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// How the parts of the editor lie around the picture.
enum EditorForm {
  /// Bars and controls under the picture, as wide as the surface.
  phone,

  /// The controls in a column beside the picture.
  column,

  /// Bars that float over the window, one at rest and two in a tool with
  /// controls; the page under the editor is seen blurred.
  window,
}

/// What the parts of the preset skin are drawn and worded with.
///
/// [forEnvironment] gives the preset of a platform; a host changes what it has
/// its own for:
///
/// ```dart
/// final preset = EditorLook.forEnvironment(environment);
/// final look = preset.copyWith(
///   tokens: preset.tokens.copyWith(accent: const Color(0xFF34C759)),
/// );
/// ```
@immutable
final class EditorLook {
  /// Creates a look; the defaults are the preset's.
  const EditorLook({
    this.form,
    this.tokens = const EditorTokens(),
    this.labels = const EditorLabels(),
    this.glyphs = const EditorGlyphs(),
    this.motion = const EditorMotion(),
    this.press = const EditorPressTokens(),
    this.colours = const ColorLabels(),
    this.colourTokens = const ColorTokens(),
    this.draw = const EditorDrawLook(),
  });

  /// The preset for [environment]: [$Desktop] on macOS, Windows and Linux, and
  /// on phones and the web the one whose form follows the width.
  factory EditorLook.forEnvironment(EditEnvironment environment) =>
      switch (environment.platform) {
        EditPlatform.macOS || EditPlatform.desktop => $Desktop,
        EditPlatform.iOS => const EditorLook(press: EditorPressTokens.$IOS),
        EditPlatform.android || EditPlatform.web => const EditorLook(),
      };

  /// The look in a window, whatever its width.
  static const EditorLook $Desktop = EditorLook(
    form: EditorForm.window,
    tokens: EditorTokens.$Desktop,
    glyphs: EditorGlyphs.$Desktop,
    motion: EditorMotion.$Desktop,
    press: EditorPressTokens.$Desktop,
    colourTokens: ColorTokens.$Desktop,
    draw: EditorDrawLook.$Desktop,
  );

  /// The form; null for the one that fits the live width, which [formOf]
  /// gives.
  final EditorForm? form;

  /// The colours and the type.
  final EditorTokens tokens;

  /// The words.
  final EditorLabels labels;

  /// The signs.
  final EditorGlyphs glyphs;

  /// The movements.
  final EditorMotion motion;

  /// Everything that is tapped.
  final EditorPressTokens press;

  /// The words of the colours, their picker and the eyedropper.
  final ColorLabels colours;

  /// The look of the colours, their picker and the other sheets.
  final ColorTokens colourTokens;

  /// Drawing, texts and stickers.
  final EditorDrawLook draw;

  /// The form [surface] is drawn in: [form], else a column in a wide window and
  /// the phone's in a narrow one, on every platform. Ask on every build, the
  /// width is live.
  EditorForm formOf(EditSurfaceController surface) =>
      form ??
      switch (surface.policy.environment.width) {
        EditWidthClass.narrow => EditorForm.phone,
        EditWidthClass.wide => EditorForm.column,
      };

  /// This look with the given fields replaced.
  EditorLook copyWith({
    EditorForm? Function()? form,
    EditorTokens? tokens,
    EditorLabels? labels,
    EditorGlyphs? glyphs,
    EditorMotion? motion,
    EditorPressTokens? press,
    ColorLabels? colours,
    ColorTokens? colourTokens,
    EditorDrawLook? draw,
  }) => EditorLook(
    form: form == null ? this.form : form(),
    tokens: tokens ?? this.tokens,
    labels: labels ?? this.labels,
    glyphs: glyphs ?? this.glyphs,
    motion: motion ?? this.motion,
    press: press ?? this.press,
    colours: colours ?? this.colours,
    colourTokens: colourTokens ?? this.colourTokens,
    draw: draw ?? this.draw,
  );
}
