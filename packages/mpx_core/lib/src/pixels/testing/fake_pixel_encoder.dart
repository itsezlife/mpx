import 'dart:async';
import 'dart:typed_data';

import 'package:mpx_core/src/edit/output_spec.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/pixels/pixel_encoder.dart';
import 'package:mpx_core/src/pixels/pixel_image.dart';

/// What a [FakePixelEncoder] was asked.
typedef FakePixelEncodeRequest = ({
  PixelImage pixels,
  StillFormat format,
  int quality,
  bool alpha,
  String? outputPath,
});

/// A [PixelEncoder] for tests: it writes a form of its own that [decode]
/// reads back, keeps its files in [files] and records every request.
final class FakePixelEncoder implements PixelEncoder {
  /// Creates an encoder that writes [formats].
  FakePixelEncoder({
    this.formats = const {StillFormat.jpeg, StillFormat.png, StillFormat.webp},
  });

  @override
  final Set<StillFormat> formats;

  /// Every request, oldest first.
  final List<FakePixelEncodeRequest> requests = [];

  /// The files written, by path.
  final Map<String, Uint8List> files = {};

  /// Fails the next requests with this, while it is set.
  PixelEncodeFailed? failure;

  /// Whether answers wait for [answerHeld].
  bool hold = false;

  final List<Completer<void>> _held = [];

  /// Answers every held request.
  void answerHeld() {
    final held = List.of(_held);
    _held.clear();
    for (final request in held) {
      request.complete();
    }
  }

  @override
  Future<EncodedPixels> encode(
    PixelImage pixels, {
    required StillFormat format,
    int quality = 87,
    bool alpha = false,
    String? outputPath,
  }) async {
    requests.add((
      pixels: pixels,
      format: format,
      quality: quality,
      alpha: alpha,
      outputPath: outputPath,
    ));
    if (hold) {
      final gate = Completer<void>();
      _held.add(gate);
      await gate.future;
    }
    if (failure case final failure?) throw failure;
    if (!formats.contains(format)) {
      throw const PixelEncodeFailed(PixelEncodeFailed.unsupportedFormat);
    }
    final bytes = _write(pixels, keepsAlpha: alpha && format.hasAlpha);
    if (outputPath != null) files[outputPath] = bytes;
    return EncodedPixels(
      format: format,
      size: pixels.size,
      byteSize: bytes.length,
      bytes: outputPath == null ? bytes : null,
    );
  }

  static const int _header = 8;

  static Uint8List _write(PixelImage pixels, {required bool keepsAlpha}) {
    final bytes = Uint8List(_header + pixels.rgba.length)
      ..setAll(_header, pixels.rgba);
    ByteData.sublistView(bytes)
      ..setUint32(0, pixels.size.width)
      ..setUint32(4, pixels.size.height);
    if (!keepsAlpha) {
      // Premultiplied colours are already what shows over black.
      for (var alpha = _header + 3; alpha < bytes.length; alpha += 4) {
        bytes[alpha] = 0xFF;
      }
    }
    return bytes;
  }

  /// The pixels of a still this fake encoded.
  static PixelImage decode(Uint8List bytes) {
    final header = ByteData.sublistView(bytes);
    return PixelImage(
      size: MediaDimensions(header.getUint32(0), header.getUint32(4)),
      rgba: Uint8List.sublistView(bytes, _header),
    );
  }
}
