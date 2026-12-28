import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_capture/src/pixels/dart_pixel_encoder.dart';
import 'package:mpx_capture/src/platform/capture_channel.dart';
import 'package:mpx_core/mpx_core.dart';

/// The encoder of the running native platform.
PixelEncoder $pixelEncoder() => switch (defaultTargetPlatform) {
  TargetPlatform.android => const PlatformPixelEncoder$VM({
    StillFormat.jpeg,
    StillFormat.png,
    StillFormat.webp,
  }),
  TargetPlatform.iOS || TargetPlatform.macOS => const PlatformPixelEncoder$VM({
    StillFormat.jpeg,
    StillFormat.png,
  }),
  TargetPlatform.windows ||
  TargetPlatform.linux ||
  TargetPlatform.fuchsia => const DartPixelEncoder(),
};

/// The encoder of the plugin's native side.
///
/// Method `pixelsEncode`: `rgba`, `width`, `height`, `format`, `quality`,
/// `alpha` and `output` in; `size` and, without an output, `bytes` back.
final class PlatformPixelEncoder$VM implements PixelEncoder {
  /// Creates the encoder of a platform that writes [formats].
  const PlatformPixelEncoder$VM(this.formats);

  @override
  final Set<StillFormat> formats;

  @override
  Future<EncodedPixels> encode(
    PixelImage pixels, {
    required StillFormat format,
    int quality = 87,
    bool alpha = false,
    String? outputPath,
  }) async {
    if (!formats.contains(format)) {
      throw const PixelEncodeFailed(PixelEncodeFailed.unsupportedFormat);
    }
    final Map<Object?, Object?>? map;
    try {
      // Not [CaptureChannel.invoke]: it drops the native code of an error,
      // and a caller tells a full disk from a failed encoding by it.
      map = await CaptureChannel.methods.invokeMethod('pixelsEncode', {
        'rgba': pixels.rgba,
        'width': pixels.size.width,
        'height': pixels.size.height,
        'format': format.name,
        'quality': quality,
        'alpha': alpha,
        'output': outputPath,
      });
    } on PlatformException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        PixelEncodeFailed(error.code, cause: error),
        stackTrace,
      );
    } on MissingPluginException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        PixelEncodeFailed('noNativeSide', cause: error),
        stackTrace,
      );
    }
    return EncodedPixels(
      format: format,
      size: pixels.size,
      byteSize: map!['size']! as int,
      bytes: map['bytes'] as Uint8List?,
    );
  }
}
