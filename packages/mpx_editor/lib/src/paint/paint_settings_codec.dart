import 'dart:convert';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/paint/paint_settings.dart';
import 'package:mpx_editor/src/paint/paint_tool.dart';

/// [PaintSettings] ↔ the string an `EditorMemory` keeps.
///
/// ## Format
///
/// A JSON object:
///
/// | Key | Value |
/// | --- | --- |
/// | `brush` | the name of the brush in hand |
/// | `fills` | whether shapes are filled |
/// | `tools` | an object from a brush's name to `{"color": argb, "size": 0 to 1}` |
///
/// ## Decoding
///
/// A brush in `tools` that this version does not know is left out. Everything
/// else that is missing or of another type throws a [FormatException] that
/// names the field.
final class PaintSettingsCodec extends Codec<PaintSettings, String> {
  /// Creates the codec.
  const PaintSettingsCodec();

  @override
  Converter<PaintSettings, String> get encoder => const _Encoder();

  @override
  Converter<String, PaintSettings> get decoder => const _Decoder();
}

abstract final class _Key {
  static const String brush = 'brush';
  static const String fills = 'fills';
  static const String tools = 'tools';
  static const String color = 'color';
  static const String size = 'size';
}

final class _Encoder extends Converter<PaintSettings, String> {
  const _Encoder();

  @override
  String convert(PaintSettings input) => jsonEncode({
    _Key.brush: input.brush.name,
    _Key.fills: input.fillsShapes,
    _Key.tools: {
      for (final MapEntry(key: brush, value: tool) in input.tools.entries)
        brush.name: {_Key.color: tool.color.argb, _Key.size: tool.size},
    },
  });
}

final class _Decoder extends Converter<String, PaintSettings> {
  const _Decoder();

  @override
  PaintSettings convert(String input) {
    final fields = _read<Map<String, Object?>>(jsonDecode(input), 'settings');
    final name = _read<String>(fields[_Key.brush], _Key.brush);
    final brushes = PaintBrush.values.asNameMap();
    return PaintSettings(
      brush:
          brushes[name] ??
          (throw FormatException('${_Key.brush}: no such brush', name)),
      fillsShapes: _read<bool>(fields[_Key.fills], _Key.fills),
      tools: {
        for (final MapEntry(:key, :value) in _read<Map<String, Object?>>(
          fields[_Key.tools],
          _Key.tools,
        ).entries)
          ?brushes[key]: _tool(value, key),
      },
    );
  }

  static PaintTool _tool(Object? json, String brush) {
    final fields = _read<Map<String, Object?>>(json, '${_Key.tools}.$brush');
    final at = '${_Key.tools}.$brush';
    return PaintTool(
      color: EditColor(_read<int>(fields[_Key.color], '$at.${_Key.color}')),
      size: _read<num>(fields[_Key.size], '$at.${_Key.size}').toDouble(),
    );
  }

  static T _read<T>(Object? value, String field) => value is T
      ? value
      : throw FormatException('$field: expected $T, got ${value.runtimeType}');
}
