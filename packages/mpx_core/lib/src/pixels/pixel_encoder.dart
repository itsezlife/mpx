import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/edit/output_spec.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/pixels/pixel_image.dart';

/// The seam through which rendered pixels become a still's file.
///
/// The engine draws an edited still but writes no JPEG; the platform's
/// encoders do. Implemented by the capture package; taken by whoever renders,
/// which then needs no plugin.
///
/// `PixelEncoderContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class PixelEncoder {
  /// The formats this platform writes. [StillFormat.jpeg] and
  /// [StillFormat.png] always; [StillFormat.webp] where there is an encoder.
  /// See [PixelEncoderFormats.formatFor].
  Set<StillFormat> get formats;

  /// Encodes [pixels] as [format], off the UI isolate, at their own size and
  /// upright. The pixels must not change until it completes.
  ///
  /// [quality] is 0 to 100; a lossless format ignores it. With [alpha] the
  /// transparency is kept, in a format that has it. Otherwise the result is
  /// opaque, what was transparent showing over black: a caller that wants
  /// another ground draws it.
  ///
  /// The file goes to [outputPath], replaced when it exists, in a directory
  /// that must exist; without one, and always on the web, it comes back in
  /// [EncodedPixels.bytes].
  ///
  /// Fails with a [PixelEncodeFailed]; no file is left then.
  Future<EncodedPixels> encode(
    PixelImage pixels, {
    required StillFormat format,
    int quality = 87,
    bool alpha = false,
    String? outputPath,
  });
}

/// Which format to ask a [PixelEncoder] for.
extension PixelEncoderFormats on PixelEncoder {
  /// [wanted] where this platform writes it, else [StillFormat.png], which
  /// loses nothing: neither the alpha nor detail, only size.
  StillFormat formatFor(StillFormat wanted) =>
      formats.contains(wanted) ? wanted : StillFormat.png;
}

/// A still a [PixelEncoder] wrote.
@immutable
final class EncodedPixels {
  /// Describes the still.
  const EncodedPixels({
    required this.format,
    required this.size,
    required this.byteSize,
    this.bytes,
  });

  /// The format it is in.
  final StillFormat format;

  /// Its size in pixels.
  final MediaDimensions size;

  /// Its size in bytes.
  final int byteSize;

  /// The encoded still, or null when it went to a file.
  final Uint8List? bytes;

  @override
  String toString() =>
      'EncodedPixels(${format.name}, ${size.width} x ${size.height}, '
      '$byteSize B)';
}

/// The pixels could not be encoded or written.
final class PixelEncodeFailed implements Exception {
  /// Creates the failure.
  const PixelEncodeFailed(this.code, {this.cause});

  /// The [code] of a format outside [PixelEncoder.formats].
  static const String unsupportedFormat = 'unsupportedFormat';

  /// The [code] of a file that could not be written.
  static const String unwritable = 'unwritable';

  /// A short, stable reason free of user content: [unsupportedFormat],
  /// [unwritable], or the implementation's own.
  final String code;

  /// The underlying error, for logs; may carry user content.
  final Object? cause;

  @override
  String toString() => 'PixelEncodeFailed($code)';
}
