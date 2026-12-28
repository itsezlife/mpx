import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// One entry of the ratio list.
@immutable
sealed class CropRatio {
  const CropRatio();

  /// No lock: the frame takes any ratio.
  const factory CropRatio.free() = CropRatio$Free;

  /// The ratio of the picture itself.
  const factory CropRatio.original() = CropRatio$Original;

  /// [width] by [height].
  const factory CropRatio.of(int width, int height) = CropRatio$Of;

  /// The same entry for a frame that stands when this one lies, or the
  /// reverse; [CropRatio.free] and [CropRatio.original] have no such pair.
  CropRatio get inverted;

  /// The ratio on screen for a picture that is [picture] by its ratio on
  /// screen; null when free.
  EditRatio? resolve(EditRatio picture);
}

/// See [CropRatio.free].
final class CropRatio$Free extends CropRatio {
  /// Creates the entry.
  const CropRatio$Free();

  @override
  CropRatio get inverted => const CropRatio$Free();

  @override
  EditRatio? resolve(EditRatio picture) => null;

  @override
  bool operator ==(Object other) => other is CropRatio$Free;

  @override
  int get hashCode => (CropRatio$Free).hashCode;

  @override
  String toString() => 'CropRatio.free()';
}

/// See [CropRatio.original].
final class CropRatio$Original extends CropRatio {
  /// Creates the entry.
  const CropRatio$Original();

  @override
  CropRatio get inverted => const CropRatio$Original();

  @override
  EditRatio? resolve(EditRatio picture) => picture;

  @override
  bool operator ==(Object other) => other is CropRatio$Original;

  @override
  int get hashCode => (CropRatio$Original).hashCode;

  @override
  String toString() => 'CropRatio.original()';
}

/// See [CropRatio.of].
final class CropRatio$Of extends CropRatio {
  /// Creates the entry.
  const CropRatio$Of(this.width, this.height)
    : assert(width > 0 && height > 0, 'Both shares must be positive.');

  /// The width's share.
  final int width;

  /// The height's share.
  final int height;

  @override
  CropRatio get inverted => CropRatio$Of(height, width);

  @override
  EditRatio? resolve(EditRatio picture) => EditRatio(width, height);

  @override
  bool operator ==(Object other) =>
      other is CropRatio$Of && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(CropRatio$Of, width, height);

  @override
  String toString() => 'CropRatio.of($width, $height)';
}
