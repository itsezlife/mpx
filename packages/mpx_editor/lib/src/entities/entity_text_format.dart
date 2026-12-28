import 'dart:math' as math;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/painting.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entity_inline_text.dart';
import 'package:mpx_editor/src/entities/entity_typeface.dart';

/// Everything the lines of a text depend on: what the render draws it with
/// and what the field over it is given, so both break them alike.
///
/// It is in the entity's own units, source pixels before the placement's
/// scale, and both lay the text out in them; what shows it smaller or larger
/// scales the finished lines. A field laid out at the size it is seen at does
/// not do: the advances of emoji, for one, are not in proportion to the font
/// size, and now and then a line breaks elsewhere.
///
/// Nothing comes from the interface's settings: a larger or a bolder text is
/// for reading, and this is a part of a picture.
final class EntityTextFormat {
  /// Creates the format of [text] over a picture of [source] size.
  factory EntityTextFormat(
    EditEntity$Text text, {
    required MediaDimensions source,
    EntityTypefaces typefaces = EntityTypefaces.system,
  }) {
    final size = text.size * source.width;
    final typeface = typefaces.of(text.typeface);
    final (:letters, :frame) = _colorsOf(text);
    return EntityTextFormat._(
      inline: EntityInlineText.of(text),
      size: size,
      style: TextStyle(
        // Without inheriting: nothing of what is around a field gets in.
        inherit: false,
        color: letters,
        fontSize: size,
        fontWeight: typeface.weight,
        fontStyle: typeface.isItalic ? FontStyle.italic : FontStyle.normal,
        fontFamily: typeface.families.firstOrNull,
        fontFamilyFallback: [...typeface.families.skip(1)],
        textBaseline: TextBaseline.alphabetic,
        decoration: TextDecoration.none,
      ),
      align: switch (text.align) {
        EntityTextAlign.start => TextAlign.start,
        EntityTextAlign.center => TextAlign.center,
        EntityTextAlign.end => TextAlign.end,
      },
      direction: _directionOf(text.text),
      width: _grid(math.max(1, text.maxWidth - 2 * size * _insetShare)),
      frame: frame,
    );
  }

  EntityTextFormat._({
    required this.inline,
    required this.size,
    required this.style,
    required this.align,
    required this.direction,
    required this.width,
    required this.frame,
  });

  static const double _insetShare = 1 / 3;
  static const double _pictureShare = 1.2;

  /// What is laid out.
  final EntityInlineText inline;

  /// The font size.
  final double size;

  /// The letters' style.
  final TextStyle style;

  /// The side the lines line up on.
  final TextAlign align;

  /// The direction the text is read in: that of its first letter, as there is
  /// none in the recipe and it must not depend on the interface's.
  final TextDirection direction;

  /// Whose shapes of a letter the languages do not agree on, and with them
  /// which font and how high a line. The device's, not the app's: a field
  /// would take the app's when it is not told, and a render has no app around
  /// it.
  final Locale locale = PlatformDispatcher.instance.locale;

  /// Where the lines break. The frame, or the room for one, is outside of it,
  /// so another style does not move a word.
  final double width;

  /// The frame's colour; null for a text without one.
  final Color? frame;

  /// How far a frame reaches beyond its line on either side.
  double get inset => size * _insetShare;

  /// The side of the square a picture inside the text takes.
  double get pictureSide => _grid(size * _pictureShare);

  /// The line height's floor: none but the letters' own.
  StrutStyle get strut => StrutStyle.disabled.inheritFromTextStyle(style);

  /// Whole ascents and descents, on the first and the last line too.
  static const TextHeightBehavior heights = TextHeightBehavior();

  /// The span to lay out, for [typed] when a field is a moment ahead of the
  /// entity, a picture's place filled by what [pictureOf] gives for it.
  /// [composing] is what an input method is still at.
  TextSpan span({
    required InlineSpan Function(EntityInlinePicture picture) pictureOf,
    EntityInlineText? typed,
    TextRange composing = TextRange.empty,
  }) {
    final EntityInlineText(:text, :pictures) = typed ?? inline;
    final hasComposing =
        composing.isValid &&
        !composing.isCollapsed &&
        composing.end <= text.length;
    final underlined = style.copyWith(
      decoration: TextDecoration.underline,
      decorationColor: style.color,
    );
    final children = <InlineSpan>[];
    void letters(int start, int end) {
      if (start >= end) return;
      if (!hasComposing) {
        children.add(TextSpan(text: text.substring(start, end), style: style));
        return;
      }
      final from = composing.start.clamp(start, end);
      final to = composing.end.clamp(start, end);
      for (final (begin, stop, isComposing) in [
        (start, from, false),
        (from, to, true),
        (to, end, false),
      ]) {
        if (begin >= stop) continue;
        children.add(
          TextSpan(
            text: text.substring(begin, stop),
            style: isComposing ? underlined : style,
          ),
        );
      }
    }

    var end = 0;
    for (final picture in pictures) {
      letters(end, picture.offset);
      children.add(pictureOf(picture));
      end = picture.offset + 1;
    }
    letters(end, text.length);
    return TextSpan(style: style, children: children);
  }

  // A sixteenth: sums and differences of such numbers are exact, and a field
  // adds the caret's width to this one and takes it away again.
  static double _grid(double value) => (value * 16).floorToDouble() / 16;

  static ({Color letters, Color? frame}) _colorsOf(EditEntity$Text text) {
    const black = Color(0xFF000000);
    const white = Color(0xFFFFFFFF);
    final color = Color(text.color.argb);
    final brightness = 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b;
    final isDark = brightness < 0.25;
    return switch (text.style) {
      EntityTextStyle.filled => (
        letters: brightness >= 0.721 ? black : white,
        frame: color,
      ),
      EntityTextStyle.semi => (
        letters: color,
        frame: isDark ? const Color(0x99FFFFFF) : const Color(0x99000000),
      ),
      EntityTextStyle.framed => (letters: color, frame: isDark ? white : black),
      EntityTextStyle.plain => (letters: color, frame: null),
    };
  }

  static final RegExp _letter = RegExp(r'\p{L}', unicode: true);

  static TextDirection _directionOf(String text) {
    final first = _letter.firstMatch(text)?[0]?.runes.first ?? 0;
    final isRightToLeft =
        first >= 0x0590 && first <= 0x08FF ||
        first >= 0xFB1D && first <= 0xFDFF ||
        first >= 0xFE70 && first <= 0xFEFF ||
        first >= 0x10800 && first <= 0x10FFF ||
        first >= 0x1E800 && first <= 0x1EFFF;
    return isRightToLeft ? TextDirection.rtl : TextDirection.ltr;
  }
}
