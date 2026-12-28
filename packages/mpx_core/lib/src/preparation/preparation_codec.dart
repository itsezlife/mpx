/// The stored form of the preparation values: what a journal and a reuse
/// table write for an item's input, its intent and its prepared file, and
/// read back after a restart.
///
/// Each value encodes to a JSON-safe map (strings, integers, booleans, null)
/// carrying the form's version under `v`, through its codec:
/// [PreparationInputCodec], [PreparationIntentCodec] and
/// [PreparedMediaCodec]. The values themselves know no stored form: these
/// codecs are the one place it lives, so a store never builds or parses
/// these maps by hand.
///
/// ## Fields
///
/// | Value | Keys |
/// |---|---|
/// | [PreparationInput] | `path`, `mimeType`, `byteSize`; `edits` from version 2 on |
/// | [PreparationEdits] | `recipe` ([EditRecipeCodec]'s map), `settings` ([ExportSettingsCodec]'s map), `overlay` and `still` (file names), `directory`; `motion` ([EditMotionCodec]'s map) in version 3; no `v` of its own |
/// | [PreparationIntent] | `as` (`photo`, `video`, `file`); `highQuality` for a photo, `preset` for a video |
/// | [PreparedMedia] | `kind`, `path`, `isOriginal`, `byteSize`, `mimeType`, `width`, `height`, `durationUs`, `thumbnailPath`, `thumbnailWidth`, `thumbnailHeight`, `hasAudio`, `animated` |
///
/// ## Encoding
///
/// Every key is written, in the order above after `v`, an absent value as
/// null. Enums are stored by name (`CompressionPreset.name`,
/// `PreparedKind.name`), durations in microseconds, a size as its width and
/// height side by side.
///
/// In-memory bytes are not stored: `PreparedMedia.thumbnail` and
/// `PreparedMedia.bytes` decode as null. A prepared item that must survive
/// a restart names its thumbnail by `PreparedMedia.thumbnailPath`.
///
/// ## Decoding
///
/// A missing key reads as null where the value is optional. A missing
/// required key, a value of the wrong type, an unknown name, a size that is
/// not positive and a map of a version this code does not know each fail
/// with a [FormatException] naming the key, its source the map read; never
/// with a guess.
///
/// ## Versioning
///
/// Stable: a key or a name written by one version is read by every later
/// one. A change an older reader would misread takes a new version, and a
/// value is written in the lowest version that holds all of it.
///
/// | Version | Brought |
/// |---|---|
/// | 1 | the three values |
/// | 2 | an input's `edits`; a reader of version 1 would miss them and send the original, so it must refuse the input instead |
/// | 3 | the `motion` of the edits; a reader of version 2 would send the video without what moves |
library;

import 'dart:convert';

import 'package:mpx_core/src/edit/edit_recipe_codec.dart';
import 'package:mpx_core/src/edit/recipe_keys.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/preparation/compression_preset.dart';
import 'package:mpx_core/src/preparation/preparation_edits.dart';
import 'package:mpx_core/src/preparation/preparation_input.dart';
import 'package:mpx_core/src/preparation/prepared_media.dart';

/// A [PreparationInput] to and from its stored map (see the library docs).
final class PreparationInputCodec
    extends Codec<PreparationInput, Map<String, Object?>> {
  /// The codec.
  const PreparationInputCodec();

  /// The version of an input without edits.
  static const int version = _version;

  /// The version of an input with edits.
  static const int editedVersion = 2;

  /// The version of an input with edits that move.
  static const int movingVersion = 3;

  @override
  Converter<PreparationInput, Map<String, Object?>> get encoder =>
      const _InputEncoder();

  @override
  Converter<Map<String, Object?>, PreparationInput> get decoder =>
      const _InputDecoder();
}

/// A [PreparationIntent] to and from its stored map (see the library docs).
final class PreparationIntentCodec
    extends Codec<PreparationIntent, Map<String, Object?>> {
  /// The codec.
  const PreparationIntentCodec();

  /// The version every intent map written carries.
  static const int version = _version;

  @override
  Converter<PreparationIntent, Map<String, Object?>> get encoder =>
      const _IntentEncoder();

  @override
  Converter<Map<String, Object?>, PreparationIntent> get decoder =>
      const _IntentDecoder();
}

/// A [PreparedMedia] to and from its stored map, without its in-memory
/// bytes (see the library docs).
final class PreparedMediaCodec
    extends Codec<PreparedMedia, Map<String, Object?>> {
  /// The codec.
  const PreparedMediaCodec();

  /// The version every prepared-file map written carries.
  static const int version = _version;

  @override
  Converter<PreparedMedia, Map<String, Object?>> get encoder =>
      const _PreparedEncoder();

  @override
  Converter<Map<String, Object?>, PreparedMedia> get decoder =>
      const _PreparedDecoder();
}

/// The first version, which every form is still written in but an edited
/// input.
const int _version = 1;

/// Keys of the stored maps, shared by both directions.
abstract final class _Key {
  static const String version = 'v';

  // An input, and a prepared file.
  static const String path = 'path';
  static const String mimeType = 'mimeType';
  static const String byteSize = 'byteSize';

  // The edits of an input.
  static const String edits = 'edits';
  static const String recipe = 'recipe';
  static const String settings = 'settings';
  static const String overlay = 'overlay';
  static const String still = 'still';
  static const String directory = 'directory';
  static const String motion = 'motion';

  // An intent.
  static const String as = 'as';
  static const String highQuality = 'highQuality';
  static const String preset = 'preset';

  // A prepared file.
  static const String kind = 'kind';
  static const String isOriginal = 'isOriginal';
  static const String width = 'width';
  static const String height = 'height';
  static const String durationUs = 'durationUs';
  static const String thumbnailPath = 'thumbnailPath';
  static const String thumbnailWidth = 'thumbnailWidth';
  static const String thumbnailHeight = 'thumbnailHeight';
  static const String hasAudio = 'hasAudio';
  static const String animated = 'animated';
}

/// The `as` names of an intent.
abstract final class _As {
  static const String photo = 'photo';
  static const String video = 'video';
  static const String file = 'file';
}

// --- Input ------------------------------------------------------------------

final class _InputEncoder
    extends Converter<PreparationInput, Map<String, Object?>> {
  const _InputEncoder();

  @override
  Map<String, Object?> convert(PreparationInput input) => {
    _Key.version: switch (input.edits) {
      null => PreparationInputCodec.version,
      PreparationEdits(motion: null) => PreparationInputCodec.editedVersion,
      _ => PreparationInputCodec.movingVersion,
    },
    _Key.path: input.path,
    _Key.mimeType: input.mimeType,
    _Key.byteSize: input.byteSize,
    if (input.edits case final edits?)
      _Key.edits: <String, Object?>{
        _Key.recipe: const EditRecipeCodec().encode(edits.recipe),
        _Key.settings: const ExportSettingsCodec().encode(edits.settings),
        _Key.overlay: edits.overlay?.value,
        _Key.still: edits.still?.value,
        _Key.directory: edits.directory,
        if (edits.motion case final motion?)
          _Key.motion: const EditMotionCodec().encode(motion),
      },
  };
}

final class _InputDecoder
    extends Converter<Map<String, Object?>, PreparationInput> {
  const _InputDecoder();

  @override
  PreparationInput convert(Map<String, Object?> input) {
    final moving = input[_Key.version] == PreparationInputCodec.movingVersion;
    final edited =
        moving || input[_Key.version] == PreparationInputCodec.editedVersion;
    final read = edited ? _Read.unversioned(input) : _Read(input);
    return PreparationInput(
      read.required<String>(_Key.path),
      mimeType: read.optional<String>(_Key.mimeType),
      byteSize: read.optional<int>(_Key.byteSize),
      edits: edited ? _edits(read.object(_Key.edits), moving: moving) : null,
    );
  }

  static PreparationEdits _edits(_Read read, {required bool moving}) {
    final recipe = const EditRecipeCodec().decode(read.object(_Key.recipe).map);
    final settings = const ExportSettingsCodec().decode(
      read.object(_Key.settings).map,
    );
    final directory = read.required<String>(_Key.directory);
    final overlay = _file(read, _Key.overlay);
    final motion = moving
        ? const EditMotionCodec().decode(read.object(_Key.motion).map)
        : null;
    if (PreparationEdits.missing(recipe, overlay: overlay, motion: motion)
        case final key?) {
      throw FormatException(
        'The recipe needs something under "$key".',
        read.map,
      );
    }
    if (overlay != null && motion?.picture != null) {
      throw FormatException(
        'A picture that has what is under "${_Key.overlay}".',
        read.map,
      );
    }
    return PreparationEdits(
      recipe: recipe,
      settings: settings,
      overlay: overlay,
      still: _file(read, _Key.still),
      motion: motion,
      directory: directory,
    );
  }

  static RecipeAssetId? _file(_Read read, String key) {
    final name = read.optional<String>(key);
    if (name == null) return null;
    if (!RecipeAssetId.isValid(name)) {
      throw FormatException('Not a file name under "$key".', read.map);
    }
    return RecipeAssetId(name);
  }
}

// --- Intent -----------------------------------------------------------------

final class _IntentEncoder
    extends Converter<PreparationIntent, Map<String, Object?>> {
  const _IntentEncoder();

  @override
  Map<String, Object?> convert(PreparationIntent input) => {
    _Key.version: _version,
    ...switch (input) {
      PreparationIntent$Photo(:final highQuality) => {
        _Key.as: _As.photo,
        _Key.highQuality: highQuality,
      },
      PreparationIntent$Video(:final preset) => {
        _Key.as: _As.video,
        _Key.preset: preset?.name,
      },
      PreparationIntent$File() => {_Key.as: _As.file},
    },
  };
}

final class _IntentDecoder
    extends Converter<Map<String, Object?>, PreparationIntent> {
  const _IntentDecoder();

  @override
  PreparationIntent convert(Map<String, Object?> input) {
    final read = _Read(input);
    return switch (read.required<String>(_Key.as)) {
      _As.photo => PreparationIntent.photo(
        highQuality: read.required<bool>(_Key.highQuality),
      ),
      _As.video => PreparationIntent.video(
        preset: switch (read.optional<String>(_Key.preset)) {
          null => null,
          final name => read.byName(
            CompressionPreset.values,
            name,
            _Key.preset,
          ),
        },
      ),
      _As.file => const PreparationIntent.file(),
      final other => throw FormatException(
        'Unknown intent "$other" under "${_Key.as}".',
        input,
      ),
    };
  }
}

// --- Prepared file ----------------------------------------------------------

final class _PreparedEncoder
    extends Converter<PreparedMedia, Map<String, Object?>> {
  const _PreparedEncoder();

  @override
  Map<String, Object?> convert(PreparedMedia input) => {
    _Key.version: _version,
    _Key.kind: input.kind.name,
    _Key.path: input.path,
    _Key.isOriginal: input.isOriginal,
    _Key.byteSize: input.byteSize,
    _Key.mimeType: input.mimeType,
    _Key.width: input.dimensions?.width,
    _Key.height: input.dimensions?.height,
    _Key.durationUs: input.duration?.inMicroseconds,
    _Key.thumbnailPath: input.thumbnailPath,
    _Key.thumbnailWidth: input.thumbnailDimensions?.width,
    _Key.thumbnailHeight: input.thumbnailDimensions?.height,
    _Key.hasAudio: input.hasAudio,
    _Key.animated: input.animated,
  };
}

final class _PreparedDecoder
    extends Converter<Map<String, Object?>, PreparedMedia> {
  const _PreparedDecoder();

  @override
  PreparedMedia convert(Map<String, Object?> input) {
    final read = _Read(input);
    return PreparedMedia(
      kind: read.byName(
        PreparedKind.values,
        read.required<String>(_Key.kind),
        _Key.kind,
      ),
      path: read.required<String>(_Key.path),
      isOriginal: read.required<bool>(_Key.isOriginal),
      byteSize: read.required<int>(_Key.byteSize),
      mimeType: read.optional<String>(_Key.mimeType),
      dimensions: read.dimensions(_Key.width, _Key.height),
      duration: switch (read.optional<int>(_Key.durationUs)) {
        final microseconds? => Duration(microseconds: microseconds),
        null => null,
      },
      thumbnailPath: read.optional<String>(_Key.thumbnailPath),
      thumbnailDimensions: read.dimensions(
        _Key.thumbnailWidth,
        _Key.thumbnailHeight,
      ),
      hasAudio: read.required<bool>(_Key.hasAudio),
      animated: read.required<bool>(_Key.animated),
    );
  }
}

// --- Read shapes ------------------------------------------------------------

/// Typed reads of one stored map, its version checked on the way in (but by
/// the caller for an unversioned one); every failure is a [FormatException]
/// naming the key, its source the map.
extension type _Read.unversioned(Map<String, Object?> map) {
  _Read(this.map) {
    final found = map[_Key.version];
    if (found != _version) {
      throw FormatException(
        'Unknown preparation encoding version "$found".',
        map,
      );
    }
  }

  T required<T extends Object>(String key) => switch (map[key]) {
    final T value => value,
    null => throw FormatException('Missing "$key".', map),
    final other => throw FormatException(
      'Expected $T under "$key", found ${other.runtimeType}.',
      map,
    ),
  };

  T? optional<T extends Object>(String key) => switch (map[key]) {
    null => null,
    final T value => value,
    final other => throw FormatException(
      'Expected $T or null under "$key", found ${other.runtimeType}.',
      map,
    ),
  };

  /// The map under [key], read the same way; it carries no version that this
  /// codec knows.
  _Read object(String key) =>
      _Read.unversioned(required<Map<Object?, Object?>>(key).cast());

  T byName<T extends Enum>(List<T> values, String name, String key) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    throw FormatException('Unknown $key "$name".', map);
  }

  MediaDimensions? dimensions(String widthKey, String heightKey) {
    final width = optional<int>(widthKey);
    final height = optional<int>(heightKey);
    if (width == null || height == null) return null;
    if (width <= 0 || height <= 0) {
      throw FormatException('Non-positive size under "$widthKey".', map);
    }
    return MediaDimensions(width, height);
  }
}
