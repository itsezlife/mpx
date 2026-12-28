import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// How a new text looks: the last choices the user made. A session may keep
/// it for the next time.
@immutable
final class EntityTextLook {
  /// Creates the look.
  const EntityTextLook({
    this.style = EntityTextStyle.filled,
    this.color = const EditColor(0xFFFFFFFF),
    this.typeface = const TypefaceKey('default'),
    this.align = EntityTextAlign.center,
    this.size = 1 / 9,
  });

  /// The style.
  final EntityTextStyle style;

  /// The colour.
  final EditColor color;

  /// The typeface.
  final TypefaceKey typeface;

  /// The side its lines line up on.
  final EntityTextAlign align;

  /// The font size, as a fraction of the source's width.
  final double size;

  /// This look with the given fields replaced.
  EntityTextLook copyWith({
    EntityTextStyle? style,
    EditColor? color,
    TypefaceKey? typeface,
    EntityTextAlign? align,
    double? size,
  }) => EntityTextLook(
    style: style ?? this.style,
    color: color ?? this.color,
    typeface: typeface ?? this.typeface,
    align: align ?? this.align,
    size: size ?? this.size,
  );

  @override
  bool operator ==(Object other) =>
      other is EntityTextLook &&
      other.style == style &&
      other.color == color &&
      other.typeface == typeface &&
      other.align == align &&
      other.size == size;

  @override
  int get hashCode => Object.hash(style, color, typeface, align, size);
}
