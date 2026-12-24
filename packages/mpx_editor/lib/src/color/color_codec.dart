import 'dart:convert';

import 'package:mpx_core/mpx_core.dart';

/// Colours ↔ the string an `EditorMemory` keeps.
///
/// ## Format
///
/// Each colour is its eight hex digits, alpha first (`FF0A84FF`), in lower or
/// upper case when read, upper when written; a comma stands between two. No
/// colour is the empty string.
///
/// Anything else throws a [FormatException] with the place of the colour.
final class ColorListCodec extends Codec<List<EditColor>, String> {
  /// Creates the codec.
  const ColorListCodec();

  @override
  Converter<List<EditColor>, String> get encoder => const _Encoder();

  @override
  Converter<String, List<EditColor>> get decoder => const _Decoder();
}

final class _Encoder extends Converter<List<EditColor>, String> {
  const _Encoder();

  @override
  String convert(List<EditColor> input) => [
    for (final color in input)
      color.argb.toRadixString(16).padLeft(8, '0').toUpperCase(),
  ].join(',');
}

final class _Decoder extends Converter<String, List<EditColor>> {
  const _Decoder();

  static final RegExp _digits = RegExp(r'^[0-9a-fA-F]{8}$');

  @override
  List<EditColor> convert(String input) => [
    if (input.isNotEmpty)
      for (final (index, part) in input.split(',').indexed)
        _digits.hasMatch(part)
            ? EditColor(int.parse(part, radix: 16))
            : throw FormatException('colour $index: not 8 hex digits', part),
  ];
}
