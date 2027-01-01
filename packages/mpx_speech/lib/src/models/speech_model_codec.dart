import 'dart:convert';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/models/speech_model_file.dart';

/// The record a storage keeps beside a file:
///
/// ```json
/// {"format": 1, "id": "en-ru", "kind": "recogniser",
///  "languages": ["en", "ru"], "version": 10, "size": 33400935,
///  "sha256": "5215d4…", "location": "models/en-ru.gz"}
/// ```
///
/// Anything else fails with a [FormatException] that names the field.
final class SpeechModelFileCodec extends Codec<SpeechModelFile, String> {
  /// Creates the codec.
  const SpeechModelFileCodec();

  @override
  Converter<SpeechModelFile, String> get encoder => const _FileEncoder();

  @override
  Converter<String, SpeechModelFile> get decoder => const _FileDecoder();
}

/// What a person chose: the languages to write down in, the variant of each
/// language that has more than one, and the ids of the recognisers whose
/// download they paused.
typedef SpeechChoices = ({
  List<SpokenLanguage> chosen,
  List<SpokenLanguage> variants,
  List<SpeechModelId> paused,
});

/// [SpeechChoices] as a storage keeps them:
///
/// ```json
/// {"format": 1, "chosen": ["en"], "variants": ["uz-Cyrl"],
///  "paused": ["en-ru"]}
/// ```
///
/// `paused` may be missing. Anything else fails with a [FormatException] that names the field.
final class SpeechChoicesCodec extends Codec<SpeechChoices, String> {
  /// Creates the codec.
  const SpeechChoicesCodec();

  @override
  Converter<SpeechChoices, String> get encoder => const _ChoicesEncoder();

  @override
  Converter<String, SpeechChoices> get decoder => const _ChoicesDecoder();
}

abstract final class _Key {
  static const format = 'format';
  static const id = 'id';
  static const kind = 'kind';
  static const languages = 'languages';
  static const version = 'version';
  static const size = 'size';
  static const sha256 = 'sha256';
  static const location = 'location';
  static const chosen = 'chosen';
  static const variants = 'variants';
  static const paused = 'paused';
}

const int _format = 1;

final class _FileEncoder extends Converter<SpeechModelFile, String> {
  const _FileEncoder();

  @override
  String convert(SpeechModelFile input) => jsonEncode({
    _Key.format: _format,
    _Key.id: input.id,
    _Key.kind: input.kind.name,
    _Key.languages: [for (final language in input.languages) language.tag],
    _Key.version: input.version,
    _Key.size: input.size,
    _Key.sha256: input.sha256,
    _Key.location: input.location,
  });
}

final class _FileDecoder extends Converter<String, SpeechModelFile> {
  const _FileDecoder();

  @override
  SpeechModelFile convert(String input) {
    final fields = _Fields.of(input);
    final kind = fields.read<String>(_Key.kind);
    return SpeechModelFile.checked(
      id: fields.read(_Key.id),
      kind:
          SpeechModelKind.values.asNameMap()[kind] ??
          (throw FormatException('${_Key.kind} is unknown', kind)),
      languages: fields.languages(_Key.languages),
      version: fields.read(_Key.version),
      size: fields.read(_Key.size),
      sha256: fields.read(_Key.sha256),
      location: fields.read(_Key.location),
    );
  }
}

final class _ChoicesEncoder extends Converter<SpeechChoices, String> {
  const _ChoicesEncoder();

  @override
  String convert(SpeechChoices input) => jsonEncode({
    _Key.format: _format,
    _Key.chosen: [for (final language in input.chosen) language.tag],
    _Key.variants: [for (final language in input.variants) language.tag],
    _Key.paused: input.paused,
  });
}

final class _ChoicesDecoder extends Converter<String, SpeechChoices> {
  const _ChoicesDecoder();

  @override
  SpeechChoices convert(String input) {
    final fields = _Fields.of(input);
    return (
      chosen: fields.languages(_Key.chosen),
      variants: fields.languages(_Key.variants),
      paused: fields.ids(_Key.paused),
    );
  }
}

extension type _Fields(Map<String, Object?> _fields) {
  factory _Fields.of(String input) {
    final fields = switch (jsonDecode(input)) {
      final Map<String, Object?> fields => _Fields(fields),
      _ => throw FormatException('Not an object', input),
    };
    final format = fields.read<int>(_Key.format);
    if (format != _format) {
      throw FormatException('${_Key.format} is unknown', format);
    }
    return fields;
  }

  T read<T>(String key) => switch (_fields[key]) {
    final T value => value,
    final other => throw FormatException('$key is no $T', other),
  };

  List<SpeechModelId> ids(String key) => [
    for (final id in read<List<Object?>?>(key) ?? const [])
      if (id is String)
        SpeechModelId(id)
      else
        throw FormatException('$key has something else than ids', id),
  ];

  List<SpokenLanguage> languages(String key) => [
    for (final tag in read<List<Object?>>(key))
      if (tag is String)
        SpokenLanguage(tag)
      else
        throw FormatException('$key has something else than tags', tag),
  ];
}
