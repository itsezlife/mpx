import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:mpx_editor/src/skin/window/window_size_tokens.dart';
import 'package:mpx_editor/src/skin/window/window_video_tokens.dart';

/// The measures of the window form: where the picture and the bars lie, and
/// what is on a bar. The bars' colours and height are those of `EditorTokens`.
@immutable
final class EditorWindowTokens {
  /// Creates tokens; the defaults are the preset look.
  const EditorWindowTokens({
    this.around = const EdgeInsets.fromLTRB(25, 25, 25, 29),
    this.barWidth = 418,
    this.barSide = 2,
    this.barFloor = 20,
    this.barGap = 6,
    this.barRadius = 24,
    this.barTravel = 2,
    this.controls = const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    this.button = 48,
    this.leastButton = 32,
    this.pressRadius = 20,
    this.glyph = 28,
    this.menuGlyph = 23,
    this.drawGlyph = 28,
    this.undoGlyph = 24,
    this.word = const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    this.wordSide = 22,
    this.leastWordSide = 10,
    this.wordInset = 4,
    this.wordScale = 1.3,
    this.wordHover = const Color(0x18000000),
    this.size = const EditorWindowSizeTokens(),
    this.backdrop = const EditorBackdropTokens(),
    this.video = const EditorWindowVideoTokens(),
  });

  /// Kept free around the picture, to the window's edges and, at the bottom, to
  /// the bars: 20, and 5 for the marks of the crop's frame.
  final EdgeInsets around;

  /// How wide a bar is where the window has the room.
  final double barWidth;

  /// Kept free beside a bar where it has not.
  final double barSide;

  /// Under the lowest bar.
  final double barFloor;

  /// Between two bars.
  final double barGap;

  /// The radius of a bar's corners: half of the height of the lowest one, which
  /// is round at its ends.
  final double barRadius;

  /// How far under the window's top a bar is when it is gone, in heights of the
  /// window.
  final double barTravel;

  /// Around controls that are higher than a bar: the colours' and the cutout's.
  final EdgeInsets controls;

  /// The width of a sign's button.
  final double button;

  /// And where the bar is full.
  final double leastButton;

  /// How far the press shows around the middle of a sign's button.
  final double pressRadius;

  /// The signs of the turn, the mirror and the tools.
  final double glyph;

  /// The signs that open a menu in the crop.
  final double menuGlyph;

  /// The signs of what is laid over the picture.
  final double drawGlyph;

  /// The signs of undo and redo.
  final double undoGlyph;

  /// The words that leave a tool or the editor, as they are written.
  final TextStyle word;

  /// Beside a word, on its plate.
  final double wordSide;

  /// And where the bar is full.
  final double leastWordSide;

  /// Around the plate of a word.
  final double wordInset;

  /// How much larger than 1 the words get with the user's text size at the
  /// most: a bar is not higher then.
  final double wordScale;

  /// The plate of a word under a pointer.
  final Color wordHover;

  /// The line for the size of a brush or a text.
  final EditorWindowSizeTokens size;

  /// What is behind the picture where the background lets it through.
  final EditorBackdropTokens backdrop;

  /// A video, and where the picture and the bars lie with one.
  final EditorWindowVideoTokens video;

  /// These tokens with the given fields replaced.
  EditorWindowTokens copyWith({
    EdgeInsets? around,
    double? barWidth,
    double? barSide,
    double? barFloor,
    double? barGap,
    double? barRadius,
    double? barTravel,
    EdgeInsets? controls,
    double? button,
    double? leastButton,
    double? pressRadius,
    double? glyph,
    double? menuGlyph,
    double? drawGlyph,
    double? undoGlyph,
    TextStyle? word,
    double? wordSide,
    double? leastWordSide,
    double? wordInset,
    double? wordScale,
    Color? wordHover,
    EditorWindowSizeTokens? size,
    EditorBackdropTokens? backdrop,
    EditorWindowVideoTokens? video,
  }) => EditorWindowTokens(
    around: around ?? this.around,
    barWidth: barWidth ?? this.barWidth,
    barSide: barSide ?? this.barSide,
    barFloor: barFloor ?? this.barFloor,
    barGap: barGap ?? this.barGap,
    barRadius: barRadius ?? this.barRadius,
    barTravel: barTravel ?? this.barTravel,
    controls: controls ?? this.controls,
    button: button ?? this.button,
    leastButton: leastButton ?? this.leastButton,
    pressRadius: pressRadius ?? this.pressRadius,
    glyph: glyph ?? this.glyph,
    menuGlyph: menuGlyph ?? this.menuGlyph,
    drawGlyph: drawGlyph ?? this.drawGlyph,
    undoGlyph: undoGlyph ?? this.undoGlyph,
    word: word ?? this.word,
    wordSide: wordSide ?? this.wordSide,
    leastWordSide: leastWordSide ?? this.leastWordSide,
    wordInset: wordInset ?? this.wordInset,
    wordScale: wordScale ?? this.wordScale,
    wordHover: wordHover ?? this.wordHover,
    size: size ?? this.size,
    backdrop: backdrop ?? this.backdrop,
    video: video ?? this.video,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorWindowTokens &&
      other.around == around &&
      other.barWidth == barWidth &&
      other.barSide == barSide &&
      other.barFloor == barFloor &&
      other.barGap == barGap &&
      other.barRadius == barRadius &&
      other.barTravel == barTravel &&
      other.controls == controls &&
      other.button == button &&
      other.leastButton == leastButton &&
      other.pressRadius == pressRadius &&
      other.glyph == glyph &&
      other.menuGlyph == menuGlyph &&
      other.drawGlyph == drawGlyph &&
      other.undoGlyph == undoGlyph &&
      other.word == word &&
      other.wordSide == wordSide &&
      other.leastWordSide == leastWordSide &&
      other.wordInset == wordInset &&
      other.wordScale == wordScale &&
      other.wordHover == wordHover &&
      other.size == size &&
      other.backdrop == backdrop &&
      other.video == video;

  @override
  int get hashCode => Object.hashAll([
    around,
    barWidth,
    barSide,
    barFloor,
    barGap,
    barRadius,
    barTravel,
    controls,
    button,
    leastButton,
    pressRadius,
    glyph,
    menuGlyph,
    drawGlyph,
    undoGlyph,
    word,
    wordSide,
    leastWordSide,
    wordInset,
    wordScale,
    wordHover,
    size,
    backdrop,
    video,
  ]);
}

/// The page under the editor as its backdrop: blurred, under a tint.
@immutable
final class EditorBackdropTokens {
  /// Creates tokens; the defaults are the preset look.
  const EditorBackdropTokens({
    this.blur = 20,
    this.tint = const Color(0x80101010),
    this.tintOverLight = const Color(0xC0101010),
    this.dim = const Color(0x7F000000),
    this.dimCurve = Curves.easeOutCirc,
  });

  /// How far the page is blurred, as a standard deviation.
  final double blur;

  /// Over a dark page.
  final Color tint;

  /// Over a light page.
  final Color tintOverLight;

  /// Over the page while the backdrop comes and goes: it gets dark sooner than
  /// it gets blurred.
  final Color dim;

  /// How the [dim] comes.
  final Curve dimCurve;

  /// These tokens with the given fields replaced.
  EditorBackdropTokens copyWith({
    double? blur,
    Color? tint,
    Color? tintOverLight,
    Color? dim,
    Curve? dimCurve,
  }) => EditorBackdropTokens(
    blur: blur ?? this.blur,
    tint: tint ?? this.tint,
    tintOverLight: tintOverLight ?? this.tintOverLight,
    dim: dim ?? this.dim,
    dimCurve: dimCurve ?? this.dimCurve,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorBackdropTokens &&
      other.blur == blur &&
      other.tint == tint &&
      other.tintOverLight == tintOverLight &&
      other.dim == dim &&
      other.dimCurve == dimCurve;

  @override
  int get hashCode => Object.hash(blur, tint, tintOverLight, dim, dimCurve);
}
