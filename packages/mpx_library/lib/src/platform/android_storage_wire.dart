/// The wire of the Android storage: what the plugin tells of the device's
/// volumes and of what the app may read ([AndroidStorage],
/// [AndroidStorageCodec]).
///
/// | Channel | Call | Answer |
/// | --- | --- | --- |
/// | methods | `storage` | an [AndroidStorage] map |
/// | methods | `requestAccess` | the library's prompt, which on API 32 and below asks for the storage read permission |
/// | files events | a null event | a volume was mounted or removed: read `storage` again |
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mpx_library/src/files/file_root.dart';

/// Where the storage read permission (`READ_EXTERNAL_STORAGE`) stands.
enum AndroidReadAccess {
  /// The user granted it.
  granted,

  /// Never asked for.
  notAsked,

  /// Asked for and not granted.
  denied,

  /// The host's manifest does not declare it, so it cannot be granted.
  undeclared,
}

/// A mounted storage volume.
@immutable
final class AndroidVolume {
  /// Describes a volume.
  const AndroidVolume({
    required this.path,
    this.primary = false,
    this.uuid,
    this.label,
  });

  /// The absolute path it is mounted at.
  final String path;

  /// Whether it is the device's shared storage.
  final bool primary;

  /// The volume's id, the same each time it is mounted; null for the
  /// primary one.
  final String? uuid;

  /// The name the system shows for it.
  final String? label;

  /// The root this volume is offered as: the one id for the shared storage,
  /// one per id for the others. Null for a volume with no id, which could
  /// not be told from another.
  FileRootId? get rootId => switch (uuid) {
    _ when primary => const FileRootId('device'),
    final uuid? => FileRootId('volume:$uuid'),
    null => null,
  };

  @override
  bool operator ==(Object other) =>
      other is AndroidVolume &&
      other.path == path &&
      other.primary == primary &&
      other.uuid == uuid &&
      other.label == label;

  @override
  int get hashCode => Object.hash(path, primary, uuid, label);
}

/// The device's volumes, and what decides whether the app may list them.
@immutable
final class AndroidStorage {
  /// Describes the storage.
  const AndroidStorage({
    required this.sdk,
    required this.allFiles,
    required this.legacy,
    required this.read,
    this.volumes = const [],
    this.downloads,
  });

  /// The device's API level.
  final int sdk;

  /// Whether the user gave the app all-files access (API 30 and later).
  final bool allFiles;

  /// Whether the app sees the shared storage as plain files on API 29 and
  /// below: always until API 28, and on 29 when its manifest asks for the
  /// old storage model.
  final bool legacy;

  /// The storage read permission.
  final AndroidReadAccess read;

  /// The mounted volumes.
  final List<AndroidVolume> volumes;

  /// The absolute path of the public Downloads folder.
  final String? downloads;

  /// Whether the system lets the app list the shared storage, now or once
  /// the user grants the read permission. A permission nobody can grant
  /// leaves nothing to walk.
  bool get isWalked =>
      sdk >= 30 ? allFiles : legacy && read != AndroidReadAccess.undeclared;

  /// How a volume is reached: walked where the system allows it, the system
  /// picker, which needs no permission, everywhere else.
  FileReach get reach =>
      isWalked ? const FileReach.walked() : const FileReach.systemPicker();

  /// Whether a volume opens.
  FileRootAccess get access => switch (read) {
    _ when !isWalked || sdk >= 30 => FileRootAccess.available,
    AndroidReadAccess.notAsked => FileRootAccess.needsGrant,
    AndroidReadAccess.denied => FileRootAccess.denied,
    AndroidReadAccess.granted ||
    AndroidReadAccess.undeclared => FileRootAccess.available,
  };

  @override
  bool operator ==(Object other) =>
      other is AndroidStorage &&
      other.sdk == sdk &&
      other.allFiles == allFiles &&
      other.legacy == legacy &&
      other.read == read &&
      listEquals(other.volumes, volumes) &&
      other.downloads == downloads;

  @override
  int get hashCode => Object.hash(
    sdk,
    allFiles,
    legacy,
    read,
    Object.hashAll(volumes),
    downloads,
  );
}

/// [AndroidStorage] ↔ the map the plugin answers.
///
/// | Key | Type | Value |
/// | --- | --- | --- |
/// | `sdk` | `int` | the API level |
/// | `allFiles` | `bool` | all-files access is granted |
/// | `legacy` | `bool` | the shared storage is plain files on API 29 and below |
/// | `read` | `String` | an [AndroidReadAccess] name |
/// | `volumes` | `List` | the mounted volumes: `path` (`String`), `primary` (`bool`), `uuid` (`String?`), `label` (`String?`) |
/// | `downloads` | `String?` | the public Downloads folder |
///
/// Decoding a map whose required key is missing or holds another type throws
/// a [FormatException] naming the key.
final class AndroidStorageCodec
    extends Codec<AndroidStorage, Map<Object?, Object?>> {
  /// Creates the codec.
  const AndroidStorageCodec();

  @override
  Converter<AndroidStorage, Map<Object?, Object?>> get encoder =>
      const _AndroidStorageEncoder();

  @override
  Converter<Map<Object?, Object?>, AndroidStorage> get decoder =>
      const _AndroidStorageDecoder();
}

abstract final class _Key {
  static const sdk = 'sdk';
  static const allFiles = 'allFiles';
  static const legacy = 'legacy';
  static const read = 'read';
  static const volumes = 'volumes';
  static const downloads = 'downloads';
  static const path = 'path';
  static const primary = 'primary';
  static const uuid = 'uuid';
  static const label = 'label';
}

final class _AndroidStorageEncoder
    extends Converter<AndroidStorage, Map<Object?, Object?>> {
  const _AndroidStorageEncoder();

  @override
  Map<Object?, Object?> convert(AndroidStorage input) => {
    _Key.sdk: input.sdk,
    _Key.allFiles: input.allFiles,
    _Key.legacy: input.legacy,
    _Key.read: input.read.name,
    _Key.volumes: [
      for (final volume in input.volumes)
        {
          _Key.path: volume.path,
          _Key.primary: volume.primary,
          _Key.uuid: volume.uuid,
          _Key.label: volume.label,
        },
    ],
    _Key.downloads: input.downloads,
  };
}

final class _AndroidStorageDecoder
    extends Converter<Map<Object?, Object?>, AndroidStorage> {
  const _AndroidStorageDecoder();

  @override
  AndroidStorage convert(Map<Object?, Object?> input) => AndroidStorage(
    sdk: _required<int>(input, _Key.sdk),
    allFiles: _required<bool>(input, _Key.allFiles),
    legacy: _required<bool>(input, _Key.legacy),
    read:
        AndroidReadAccess.values.asNameMap()[_required<String>(
          input,
          _Key.read,
        )] ??
        (throw const FormatException('`${_Key.read}` is not known')),
    volumes: [
      for (final volume in _required<List<Object?>>(input, _Key.volumes))
        switch (volume) {
          final Map<Object?, Object?> map => AndroidVolume(
            path: _required<String>(map, _Key.path),
            primary: _required<bool>(map, _Key.primary),
            uuid: _optional<String>(map, _Key.uuid),
            label: _optional<String>(map, _Key.label),
          ),
          _ => throw const FormatException('`${_Key.volumes}` holds no map'),
        },
    ],
    downloads: _optional<String>(input, _Key.downloads),
  );

  static T _required<T extends Object>(Map<Object?, Object?> map, String key) =>
      _optional<T>(map, key) ?? (throw FormatException('`$key` is missing'));

  static T? _optional<T extends Object>(
    Map<Object?, Object?> map,
    String key,
  ) => switch (map[key]) {
    final T? value => value,
    _ => throw FormatException('`$key` is not a $T'),
  };
}
