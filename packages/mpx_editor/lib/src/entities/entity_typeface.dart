import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:mpx_core/mpx_core.dart';

/// The typefaces a text may have, by the key a recipe keeps.
///
/// Whoever measures, shows and renders a text needs the same ones, or its
/// lines break elsewhere: a host with its own gives them to `EntitiesPolicy`
/// and to `RenderContent`.
@immutable
final class EntityTypefaces {
  /// Creates the set, in the order a choice shows them; not empty.
  const EntityTypefaces(this.all);

  /// Six typefaces of the system's fonts: none is shipped.
  ///
  /// The handwriting of Android and of Apple's systems has Latin letters only.
  /// A host whose users write in another script gives a font that has it.
  static const EntityTypefaces system = EntityTypefaces({
    TypefaceKey('default'): EntityTypeface(),
    TypefaceKey('italic'): EntityTypeface(isItalic: true),
    TypefaceKey('serif'): EntityTypeface(
      families: ['Georgia', 'serif', 'Noto Serif', 'DejaVu Serif'],
      weight: FontWeight.w700,
    ),
    TypefaceKey('condensed'): EntityTypeface(
      families: [
        'Avenir Next Condensed',
        'sans-serif-condensed',
        'Arial Narrow',
        'Roboto Condensed',
      ],
      weight: FontWeight.w700,
    ),
    TypefaceKey('mono'): EntityTypeface(
      families: ['Menlo', 'Consolas', 'monospace', 'DejaVu Sans Mono'],
    ),
    TypefaceKey('hand'): EntityTypeface(
      families: ['Snell Roundhand', 'cursive', 'Segoe Script'],
      weight: FontWeight.w700,
    ),
  });

  /// Every typeface.
  final Map<TypefaceKey, EntityTypeface> all;

  /// The typeface of [key]; the first one for a key that is not here, so a
  /// recipe of a host's earlier set can still be read.
  EntityTypeface of(TypefaceKey key) => all[key] ?? all.values.first;

  @override
  bool operator ==(Object other) =>
      identical(other, this) ||
      other is EntityTypefaces && mapEquals(other.all, all);

  @override
  int get hashCode => Object.hashAllUnordered(all.keys);
}

/// One typeface.
@immutable
final class EntityTypeface {
  /// Creates the typeface.
  const EntityTypeface({
    this.families = const [],
    this.weight = FontWeight.w500,
    this.isItalic = false,
  });

  /// The font families, the first the device has is taken; the system's when
  /// there is none.
  final List<String> families;

  /// The weight.
  final FontWeight weight;

  /// Whether the letters lean.
  final bool isItalic;

  @override
  bool operator ==(Object other) =>
      other is EntityTypeface &&
      listEquals(other.families, families) &&
      other.weight == weight &&
      other.isItalic == isItalic;

  @override
  int get hashCode => Object.hash(Object.hashAll(families), weight, isItalic);
}
