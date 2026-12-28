import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_library/src/intake/drop_intake.dart';
import 'package:mpx_library/src/intake/file_intake.dart';
import 'package:mpx_library/src/intake/intake_kind.dart';
import 'package:mpx_library/src/intake/native_drop_intake.dart';

/// The native file intake.
Future<FileIntake> $createFileIntake() async {
  final camera = switch (defaultTargetPlatform) {
    TargetPlatform.android => true,
    TargetPlatform.iOS =>
      await _channel
          .invokeMethod<bool>('systemCameraAvailable')
          .catchError((Object _) => false),
    _ => false,
  };
  return NativeFileIntake(canCaptureWithSystemCamera: camera ?? false);
}

/// The native drop source (`super_drag_and_drop`).
DropSource? $createDropSource({FutureOr<String> Function()? directory}) =>
    NativeDropSource(directory: directory);

/// The native clipboard reader (`super_clipboard`).
ClipboardReader? $createClipboardReader() => NativeClipboardReader();

const MethodChannel _channel = MethodChannel('dev.mpx.library/methods');

/// The [FileIntake] of Android, iOS, macOS and the other desktops: the
/// system file dialog, and the system camera (the camera intent on Android,
/// the image picker's camera on iOS under the host's `MPX_LIBRARY_CAMERA`
/// condition) through the plugin.
///
/// The dialog is the plugin's document pick on Android and `file_selector`
/// elsewhere. Android's `file_selector` reads every picked file whole and
/// sends its bytes over the channel, so a pick of a few large files runs
/// the app out of memory; the plugin instead copies each picked document
/// into its cache as a stream, off the main thread, and answers paths. iOS
/// imports picked documents into the app's own folder and the desktops
/// answer the chosen paths, so `file_selector` reads no bytes there.
final class NativeFileIntake implements FileIntake {
  /// Creates the intake; [canCaptureWithSystemCamera] says whether the
  /// platform has the system camera.
  const NativeFileIntake({required this.canCaptureWithSystemCamera});

  @override
  final bool canCaptureWithSystemCamera;

  @override
  Future<List<IntakeFile>> pickFiles({
    IntakeFilter filter = IntakeFilter.allFiles,
    bool multiple = true,
  }) async {
    final groups = _groups(filter);
    if (defaultTargetPlatform == TargetPlatform.android) {
      final picked = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'pickDocuments',
        {
          'multiple': multiple,
          'mimeTypes': [for (final group in groups) ...?group.mimeTypes],
        },
      );
      return [
        for (final map in picked ?? const <Map<Object?, Object?>>[])
          _codec.decode(map),
      ];
    }
    final files = multiple
        ? await openFiles(acceptedTypeGroups: groups)
        : [?await openFile(acceptedTypeGroups: groups)];
    return [for (final file in files) await _intakeOf(file)];
  }

  @override
  Future<IntakeFile?> captureWithSystemCamera(IntakeCaptureKind kind) async {
    if (!canCaptureWithSystemCamera) {
      throw UnsupportedError('no system camera here');
    }
    final Map<Object?, Object?>? map;
    try {
      map = await _channel.invokeMethod<Map<Object?, Object?>>('systemCamera', {
        'kind': kind.name,
      });
    } on PlatformException {
      return null;
    }
    if (map == null) return null;
    return _codec.decode(map);
  }

  static const _codec = _IntakeFileMapCodec();

  static Future<IntakeFile> _intakeOf(XFile file) async => IntakeFile(
    source: IntakeSource.path(file.path),
    name: file.name,
    size: await file.length(),
    mimeType: file.mimeType ?? IntakeKind.mimeOf(file.name),
    modified: await file.lastModified(),
  );

  static const _images = (
    extensions: ['jpg', 'jpeg', 'png', 'gif', 'webp', 'heic', 'heif', 'bmp'],
    mime: 'image/*',
    uti: 'public.image',
  );
  static const _videos = (
    extensions: ['mp4', 'mov', 'm4v', 'webm', 'mkv', '3gp'],
    mime: 'video/*',
    uti: 'public.movie',
  );

  static List<XTypeGroup> _groups(IntakeFilter filter) {
    XTypeGroup group(
      String label,
      List<({List<String> extensions, String mime, String uti})> kinds,
    ) => XTypeGroup(
      label: label,
      extensions: [for (final kind in kinds) ...kind.extensions],
      mimeTypes: [for (final kind in kinds) kind.mime],
      uniformTypeIdentifiers: [for (final kind in kinds) kind.uti],
      webWildCards: [for (final kind in kinds) kind.mime],
    );
    return switch (filter) {
      IntakeFilter.allFiles => const [],
      IntakeFilter.images => [
        group('images', [_images]),
      ],
      IntakeFilter.videos => [
        group('videos', [_videos]),
      ],
      IntakeFilter.imagesAndVideos => [
        group('media', [_images, _videos]),
      ],
    };
  }
}

/// [IntakeFile] ↔ the map the plugin answers for a local file it made or
/// copied (a system camera capture, a picked document's copy in its cache).
///
/// | Key | Type | Value |
/// | --- | --- | --- |
/// | `path` | `String` | absolute path of the local file |
/// | `name` | `String` | file name, with its extension |
/// | `size` | `int` | size in bytes, not negative |
/// | `mime` | `String?` | MIME type, when the platform tells |
/// | `modifiedMs` | `int?` | last change, milliseconds since the epoch |
///
/// Only a path source is on the wire: encoding a blob throws an
/// [ArgumentError]. Decoding a map whose required key is missing, or whose
/// key holds another type or a negative size, throws a [FormatException]
/// naming the key.
final class _IntakeFileMapCodec
    extends Codec<IntakeFile, Map<Object?, Object?>> {
  const _IntakeFileMapCodec();

  @override
  Converter<IntakeFile, Map<Object?, Object?>> get encoder =>
      const _IntakeFileMapEncoder();

  @override
  Converter<Map<Object?, Object?>, IntakeFile> get decoder =>
      const _IntakeFileMapDecoder();
}

abstract final class _Key {
  static const path = 'path';
  static const name = 'name';
  static const size = 'size';
  static const mime = 'mime';
  static const modifiedMs = 'modifiedMs';
}

final class _IntakeFileMapEncoder
    extends Converter<IntakeFile, Map<Object?, Object?>> {
  const _IntakeFileMapEncoder();

  @override
  Map<Object?, Object?> convert(IntakeFile input) => {
    _Key.path: switch (input.source) {
      IntakeSource$Path(:final path) => path,
      IntakeSource$Blob() => throw ArgumentError.value(
        input.source,
        'source',
        'only a local file is on the wire',
      ),
    },
    _Key.name: input.name,
    _Key.size: input.size,
    _Key.mime: input.mimeType,
    _Key.modifiedMs: input.modified?.millisecondsSinceEpoch,
  };
}

final class _IntakeFileMapDecoder
    extends Converter<Map<Object?, Object?>, IntakeFile> {
  const _IntakeFileMapDecoder();

  @override
  IntakeFile convert(Map<Object?, Object?> input) {
    final size = _required<int>(input, _Key.size);
    if (size < 0) throw FormatException('`${_Key.size}` is negative', input);
    final modified = _optional<int>(input, _Key.modifiedMs);
    return IntakeFile(
      source: IntakeSource.path(_required<String>(input, _Key.path)),
      name: _required<String>(input, _Key.name),
      size: size,
      mimeType: _optional<String>(input, _Key.mime),
      modified: modified == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(modified),
    );
  }

  static T _required<T extends Object>(Map<Object?, Object?> map, String key) =>
      switch (map[key]) {
        final T value => value,
        null => throw FormatException('`$key` is missing', map),
        _ => throw FormatException('`$key` is not a $T', map),
      };

  static T? _optional<T extends Object>(
    Map<Object?, Object?> map,
    String key,
  ) => switch (map[key]) {
    final T value => value,
    null => null,
    _ => throw FormatException('`$key` is not a $T', map),
  };
}
