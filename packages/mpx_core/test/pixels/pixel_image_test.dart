import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

void main() {
  // Opaque, half red, clear, and a colour above its alpha.
  final image = PixelImage(
    size: const MediaDimensions(4, 1),
    rgba: Uint8List.fromList([
      ...[10, 20, 30, 255],
      ...[128, 0, 64, 128],
      ...[0, 0, 0, 0],
      ...[200, 0, 0, 100],
    ]),
  );

  test('its straight colours have no alpha multiplied in', () {
    expect(image.straight(), [
      ...[10, 20, 30, 255],
      ...[255, 0, 128, 128],
      ...[0, 0, 0, 0],
      ...[255, 0, 0, 100],
    ]);
  });

  test('opaque, they are what shows over black', () {
    expect(image.straight(alpha: false), [
      ...[10, 20, 30, 255],
      ...[128, 0, 64, 255],
      ...[0, 0, 0, 255],
      ...[200, 0, 0, 255],
    ]);
    expect(image.rgba.last, 100, reason: 'a copy');
  });
}
