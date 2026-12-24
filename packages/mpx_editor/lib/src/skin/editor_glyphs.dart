import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/policy/edit_tool.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';

/// The signs of the editor; a host replaces the ones it has its own for.
///
/// Most are of the Material icon font, which an app has with
/// `uses-material-design: true`.
@immutable
final class EditorGlyphs {
  /// Creates the signs; the defaults are the preset look.
  const EditorGlyphs({
    this.close = const EditorGlyph.icon(Icons.close_rounded),
    this.done = const EditorGlyph.icon(Icons.check_rounded),
    this.undo = const EditorGlyph.icon(Icons.undo_rounded),
    this.redo = const EditorGlyph.icon(Icons.redo_rounded),
    this.reset = const EditorGlyph.icon(Icons.restart_alt_rounded),
    this.frame = const EditorGlyph.path(_Paths.crop, strokeWidth: 1.7),
    this.wheel = const EditorGlyph.icon(Icons.straighten_rounded),
    this.turn = const EditorGlyph.icon(Icons.rotate_90_degrees_ccw_rounded),
    this.mirror = const EditorGlyph.icon(Icons.flip_rounded),
    this.ratios = const EditorGlyph.icon(Icons.aspect_ratio_rounded),
    this.corners = const EditorGlyph.icon(Icons.rounded_corner_rounded),
    this.adjust = const EditorGlyph.icon(Icons.tune_rounded),
    this.tints = const EditorGlyph.icon(Icons.palette_outlined),
    this.blur = const EditorGlyph.icon(Icons.water_drop_outlined),
    this.curves = const EditorGlyph.path(_Paths.curve, strokeWidth: 1.8),
    this.blurOff = const EditorGlyph.path(_Paths.blurOff),
    this.blurRadial = const EditorGlyph.icon(Icons.blur_circular_rounded),
    this.blurLinear = const EditorGlyph.icon(Icons.blur_linear_rounded),
    this.brush = const EditorGlyph.icon(Icons.brush_outlined),
    this.shapes = const EditorGlyph.icon(Icons.category_outlined),
    this.text = const EditorGlyph.icon(Icons.text_fields_rounded),
    this.stickers = const EditorGlyph.icon(Icons.emoji_emotions_outlined),
    this.trim = const EditorGlyph.icon(Icons.content_cut_rounded),
    this.mute = const EditorGlyph.icon(Icons.volume_off_rounded),
    this.sound = const EditorGlyph.icon(Icons.volume_up_rounded),
    this.quality = const EditorGlyph.icon(Icons.high_quality_outlined),
    this.cover = const EditorGlyph.icon(Icons.image_outlined),
    this.play = const EditorGlyph.icon(Icons.play_arrow_rounded),
    this.cutout = const EditorGlyph.icon(Icons.auto_fix_high_rounded),
    this.undoCut = const EditorGlyph.icon(Icons.auto_fix_off_rounded),
    this.erase = const EditorGlyph.path(_Paths.eraser, strokeWidth: 1.7),
    this.restore = const EditorGlyph.icon(Icons.brush_outlined),
    this.outline = const EditorGlyph.path(_Paths.outline, strokeWidth: 1.7),
  });

  /// The signs in a window: a quarter turn goes clockwise there, and a text is
  /// its letter.
  static const EditorGlyphs $Desktop = EditorGlyphs(
    turn: EditorGlyph.icon(Icons.rotate_90_degrees_cw_outlined),
    text: EditorGlyph.path(_Paths.letter),
  );

  // --- The bars ---

  /// Closes the editor.
  final EditorGlyph close;

  /// Finishes the edit.
  final EditorGlyph done;

  /// Takes the last step back.
  final EditorGlyph undo;

  /// Makes it again.
  final EditorGlyph redo;

  /// Puts a tool back, where there is no room for the word.
  final EditorGlyph reset;

  // --- Crop ---

  /// [EditTool.frame].
  final EditorGlyph frame;

  /// [EditTool.wheel].
  final EditorGlyph wheel;

  /// [EditTool.turn].
  final EditorGlyph turn;

  /// [EditTool.mirror].
  final EditorGlyph mirror;

  /// [EditTool.ratios].
  final EditorGlyph ratios;

  /// The choice of the corners.
  final EditorGlyph corners;

  // --- Colour ---

  /// [EditTool.adjust].
  final EditorGlyph adjust;

  /// The tints, where they have a tab.
  final EditorGlyph tints;

  /// [EditTool.blur].
  final EditorGlyph blur;

  /// [EditTool.curves].
  final EditorGlyph curves;

  /// No blur.
  final EditorGlyph blurOff;

  /// A blur around a circle.
  final EditorGlyph blurRadial;

  /// A blur beside a band.
  final EditorGlyph blurLinear;

  // --- Paint and entities ---

  /// [EditTool.brush].
  final EditorGlyph brush;

  /// [EditTool.shapes].
  final EditorGlyph shapes;

  /// [EditTool.text].
  final EditorGlyph text;

  /// [EditTool.stickers].
  final EditorGlyph stickers;

  // --- Video ---

  /// [EditTool.trim].
  final EditorGlyph trim;

  /// [EditTool.mute].
  final EditorGlyph mute;

  /// The sound that is not turned off.
  final EditorGlyph sound;

  /// [EditTool.quality].
  final EditorGlyph quality;

  /// [EditTool.cover].
  final EditorGlyph cover;

  /// Over a video that was paused.
  final EditorGlyph play;

  // --- Cutout ---

  /// [EditTool.cutout].
  final EditorGlyph cutout;

  /// Brings the whole picture back.
  final EditorGlyph undoCut;

  /// Takes from the picture.
  final EditorGlyph erase;

  /// Brings back what was taken.
  final EditorGlyph restore;

  /// The line around what was cut out.
  final EditorGlyph outline;

  /// The sign of [tool].
  EditorGlyph of(EditTool tool) => switch (tool) {
    EditTool.frame => frame,
    EditTool.wheel => wheel,
    EditTool.turn => turn,
    EditTool.mirror => mirror,
    EditTool.ratios => ratios,
    EditTool.adjust => adjust,
    EditTool.blur => blur,
    EditTool.curves => curves,
    EditTool.brush => brush,
    EditTool.shapes => shapes,
    EditTool.text => text,
    EditTool.stickers => stickers,
    EditTool.trim => trim,
    EditTool.mute => mute,
    EditTool.quality => quality,
    EditTool.cover => cover,
    EditTool.cutout => cutout,
  };

  /// The sign of a blur of [shape], or of none.
  EditorGlyph ofBlur(RegionalBlurShape? shape) => switch (shape) {
    null => blurOff,
    RegionalBlurShape.radial => blurRadial,
    RegionalBlurShape.linear => blurLinear,
  };

  /// These signs with the given fields replaced.
  EditorGlyphs copyWith({
    EditorGlyph? close,
    EditorGlyph? done,
    EditorGlyph? undo,
    EditorGlyph? redo,
    EditorGlyph? reset,
    EditorGlyph? frame,
    EditorGlyph? wheel,
    EditorGlyph? turn,
    EditorGlyph? mirror,
    EditorGlyph? ratios,
    EditorGlyph? corners,
    EditorGlyph? adjust,
    EditorGlyph? tints,
    EditorGlyph? blur,
    EditorGlyph? curves,
    EditorGlyph? blurOff,
    EditorGlyph? blurRadial,
    EditorGlyph? blurLinear,
    EditorGlyph? brush,
    EditorGlyph? shapes,
    EditorGlyph? text,
    EditorGlyph? stickers,
    EditorGlyph? trim,
    EditorGlyph? mute,
    EditorGlyph? sound,
    EditorGlyph? quality,
    EditorGlyph? cover,
    EditorGlyph? play,
    EditorGlyph? cutout,
    EditorGlyph? undoCut,
    EditorGlyph? erase,
    EditorGlyph? restore,
    EditorGlyph? outline,
  }) => EditorGlyphs(
    close: close ?? this.close,
    done: done ?? this.done,
    undo: undo ?? this.undo,
    redo: redo ?? this.redo,
    reset: reset ?? this.reset,
    frame: frame ?? this.frame,
    wheel: wheel ?? this.wheel,
    turn: turn ?? this.turn,
    mirror: mirror ?? this.mirror,
    ratios: ratios ?? this.ratios,
    corners: corners ?? this.corners,
    adjust: adjust ?? this.adjust,
    tints: tints ?? this.tints,
    blur: blur ?? this.blur,
    curves: curves ?? this.curves,
    blurOff: blurOff ?? this.blurOff,
    blurRadial: blurRadial ?? this.blurRadial,
    blurLinear: blurLinear ?? this.blurLinear,
    brush: brush ?? this.brush,
    shapes: shapes ?? this.shapes,
    text: text ?? this.text,
    stickers: stickers ?? this.stickers,
    trim: trim ?? this.trim,
    mute: mute ?? this.mute,
    sound: sound ?? this.sound,
    quality: quality ?? this.quality,
    cover: cover ?? this.cover,
    play: play ?? this.play,
    cutout: cutout ?? this.cutout,
    undoCut: undoCut ?? this.undoCut,
    erase: erase ?? this.erase,
    restore: restore ?? this.restore,
    outline: outline ?? this.outline,
  );
}

abstract final class _Paths {
  static Path letter() => Path()
    ..fillType = PathFillType.evenOdd
    ..addPolygon(const [
      Offset(10.6, 4),
      Offset(13.4, 4),
      Offset(19.4, 20),
      Offset(16.9, 20),
      Offset(15.4, 15.8),
      Offset(8.6, 15.8),
      Offset(7.1, 20),
      Offset(4.6, 20),
    ], true)
    ..addPolygon(const [
      Offset(12, 6.6),
      Offset(14.6, 13.7),
      Offset(9.4, 13.7),
    ], true);

  // Two angles that cross, and an arrow that turns them.
  static Path crop() => Path()
    ..moveTo(22.6, 9)
    ..lineTo(11.4, 9)
    ..arcToPoint(
      const Offset(8.4, 12),
      radius: const Radius.circular(3),
      clockwise: false,
    )
    ..lineTo(8.4, 22.8)
    ..moveTo(5.6, 20.2)
    ..lineTo(16.9, 20.2)
    ..arcToPoint(
      const Offset(19.9, 17.2),
      radius: const Radius.circular(3),
      clockwise: false,
    )
    ..lineTo(19.9, 6.3)
    ..moveTo(3.6, 10.8)
    ..arcToPoint(const Offset(14.2, 3.5), radius: const Radius.circular(8.4))
    ..moveTo(11.4, 0.9)
    ..lineTo(14.2, 3.5)
    ..lineTo(11.4, 6.1);

  // A wave across a line that makes room for it.
  static Path curve() => Path()
    ..moveTo(4.2, 8.4)
    ..cubicTo(4.4, 2.4, 9.6, 2, 11, 8)
    ..lineTo(12.8, 15.6)
    ..cubicTo(14.2, 21.6, 19.4, 21.2, 19.6, 15.2)
    ..moveTo(1.8, 11.8)
    ..lineTo(8.8, 11.8)
    ..moveTo(15, 11.8)
    ..lineTo(22.2, 11.8);

  // A rubber that lies on its edge over a line, and the seam of its sleeve.
  static Path eraser() => Path()
    ..moveTo(9.4, 20.2)
    ..lineTo(3.9, 14.7)
    ..arcToPoint(const Offset(3.9, 12.3), radius: const Radius.circular(1.7))
    ..lineTo(12.3, 3.9)
    ..arcToPoint(const Offset(14.7, 3.9), radius: const Radius.circular(1.7))
    ..lineTo(20.1, 9.3)
    ..arcToPoint(const Offset(20.1, 11.7), radius: const Radius.circular(1.7))
    ..lineTo(11.6, 20.2)
    ..close()
    ..moveTo(8.1, 8.1)
    ..lineTo(15.9, 15.9)
    ..moveTo(14.5, 20.2)
    ..lineTo(20.4, 20.2);

  // A shape, and the line around it.
  static Path outline() => Path()
    ..addOval(const Rect.fromLTWH(7.6, 7.6, 8.8, 8.8))
    ..addOval(const Rect.fromLTWH(2.9, 2.9, 18.2, 18.2));

  static Path blurOff() => Path()
    ..addRect(const Rect.fromLTWH(3, 3, 18, 2))
    ..addRect(const Rect.fromLTWH(3, 19, 18, 2));
}
