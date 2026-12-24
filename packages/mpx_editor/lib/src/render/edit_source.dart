import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/edit_render_failed.dart';

/// Where the untouched original is read from.
///
/// The picture comes upright (its orientation metadata applied) and in SDR
/// sRGB. Of an animated file only the first frame is read.
@immutable
sealed class EditSource {
  const EditSource();

  /// The encoded picture in the file at [path]. Not on the web, which has no
  /// files: pass [EditSource.bytes] there.
  const factory EditSource.file(String path) = EditSource$File;

  /// The [bytes] of an encoded picture.
  const factory EditSource.bytes(Uint8List bytes) = EditSource$Bytes;

  /// A decoded, upright [image], which stays the caller's. [size] is the
  /// original's upright size when the image is a reduced copy of it.
  const factory EditSource.image(ui.Image image, {MediaDimensions? size}) =
      EditSource$Image;

  /// Reads the picture at the size [pixels] picks from its upright size; it
  /// is never scaled up. Fails with [EditRenderFailed.unreadableSource].
  Future<LoadedSource> load(MediaDimensions Function(MediaDimensions) pixels);
}

/// See [EditSource.file].
final class EditSource$File extends EditSource {
  /// Creates the source.
  const EditSource$File(this.path);

  /// The path of the file.
  final String path;

  // Read by the engine, not through this isolate's heap.
  @override
  Future<LoadedSource> load(MediaDimensions Function(MediaDimensions) pixels) =>
      _decode(() => ui.ImmutableBuffer.fromFilePath(path), pixels);

  @override
  bool operator ==(Object other) =>
      other is EditSource$File && other.path == path;

  @override
  int get hashCode => Object.hash(EditSource$File, path);

  @override
  String toString() => 'EditSource.file()';
}

/// See [EditSource.bytes].
final class EditSource$Bytes extends EditSource {
  /// Creates the source.
  const EditSource$Bytes(this.bytes);

  /// The encoded picture.
  final Uint8List bytes;

  @override
  Future<LoadedSource> load(MediaDimensions Function(MediaDimensions) pixels) =>
      _decode(() => ui.ImmutableBuffer.fromUint8List(bytes), pixels);

  @override
  bool operator ==(Object other) =>
      other is EditSource$Bytes && identical(other.bytes, bytes);

  @override
  int get hashCode => Object.hash(EditSource$Bytes, identityHashCode(bytes));

  @override
  String toString() => 'EditSource.bytes(${bytes.length} B)';
}

/// See [EditSource.image].
final class EditSource$Image extends EditSource {
  /// Creates the source.
  const EditSource$Image(this.image, {this.size});

  /// The picture.
  final ui.Image image;

  /// The original's upright size; the [image]'s own when null.
  final MediaDimensions? size;

  // Drawn as it is: it is in memory already, and scaling a copy would only
  // cost more.
  @override
  Future<LoadedSource> load(
    MediaDimensions Function(MediaDimensions) pixels,
  ) async => LoadedSource(
    image: image.clone(),
    size: size ?? MediaDimensions(image.width, image.height),
  );

  @override
  bool operator ==(Object other) =>
      other is EditSource$Image &&
      identical(other.image, image) &&
      other.size == size;

  @override
  int get hashCode => Object.hash(EditSource$Image, image, size);

  @override
  String toString() => 'EditSource.image(${image.width} x ${image.height})';
}

/// A source read for drawing.
final class LoadedSource {
  /// Creates it.
  const LoadedSource({required this.image, required this.size});

  /// The picture, at the size it was asked in; the receiver's to dispose.
  final ui.Image image;

  /// The original's upright size.
  final MediaDimensions size;
}

Future<LoadedSource> _decode(
  Future<ui.ImmutableBuffer> Function() open,
  MediaDimensions Function(MediaDimensions) pixels,
) async {
  try {
    late MediaDimensions upright;
    final codec = await ui.instantiateImageCodecWithSize(
      await open(),
      getTargetSize: (width, height) {
        upright = MediaDimensions(width, height);
        final wanted = pixels(upright);
        return ui.TargetImageSize(
          width: math.min(wanted.width, width),
          height: math.min(wanted.height, height),
        );
      },
    );
    try {
      return LoadedSource(
        image: (await codec.getNextFrame()).image,
        size: upright,
      );
    } finally {
      codec.dispose();
    }
  } on Object catch (error, stackTrace) {
    Error.throwWithStackTrace(
      EditRenderFailed(EditRenderFailed.unreadableSource, cause: error),
      stackTrace,
    );
  }
}
