import 'package:mpx_capture/src/pixels/platform_pixel_encoder_vm.dart'
    if (dart.library.js_interop) 'package:mpx_capture/src/pixels/platform_pixel_encoder_js.dart';
import 'package:mpx_core/mpx_core.dart';

/// The [PixelEncoder] of the platform the app runs on.
///
/// | Platform | JPEG and PNG | WebP |
/// | --- | --- | --- |
/// | Android | `Bitmap.compress` | yes |
/// | iOS, macOS | ImageIO | no: the system writes none |
/// | web | the browser's canvas | where the browser writes it |
/// | Windows, Linux | in Dart, on an isolate of its own; slower | no |
///
/// Files are not for the web: there the still always comes back in memory.
final class PlatformPixelEncoder implements PixelEncoder {
  /// Creates the encoder; it holds no native resource.
  const PlatformPixelEncoder();

  static final PixelEncoder _platform = $pixelEncoder();

  @override
  Set<StillFormat> get formats => _platform.formats;

  @override
  Future<EncodedPixels> encode(
    PixelImage pixels, {
    required StillFormat format,
    int quality = 87,
    bool alpha = false,
    String? outputPath,
  }) => _platform.encode(
    pixels,
    format: format,
    quality: quality,
    alpha: alpha,
    outputPath: outputPath,
  );
}
