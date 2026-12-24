import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/src/pixels/platform_pixel_encoder_vm.dart';
import 'package:mpx_capture/src/platform/capture_channel.dart';
import 'package:mpx_core/mpx_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final pixels = PixelImage(
    size: const MediaDimensions(2, 1),
    rgba: Uint8List.fromList([1, 2, 3, 255, 4, 5, 6, 255]),
  );

  tearDown(
    () => messenger.setMockMethodCallHandler(CaptureChannel.methods, null),
  );

  test('each platform names the formats it writes', () {
    const both = {StillFormat.jpeg, StillFormat.png};
    final expected = {
      TargetPlatform.android: {...both, StillFormat.webp},
      TargetPlatform.iOS: both,
      TargetPlatform.macOS: both,
      TargetPlatform.windows: both,
      TargetPlatform.linux: both,
      TargetPlatform.fuchsia: both,
    };
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final platform in TargetPlatform.values) {
      debugDefaultTargetPlatformOverride = platform;
      expect($pixelEncoder().formats, expected[platform], reason: '$platform');
    }
    debugDefaultTargetPlatformOverride = null;
  });

  test('the native side gets the pixels and the request', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(CaptureChannel.methods, (call) async {
      calls.add(call);
      return {'size': 40};
    });

    final encoded = await const PlatformPixelEncoder$VM({StillFormat.webp})
        .encode(
          pixels,
          format: StillFormat.webp,
          quality: 100,
          alpha: true,
          outputPath: '/out/still.webp',
        );

    expect(calls.single.method, 'pixelsEncode');
    expect(calls.single.arguments, {
      'rgba': pixels.rgba,
      'width': 2,
      'height': 1,
      'format': 'webp',
      'quality': 100,
      'alpha': true,
      'output': '/out/still.webp',
    });
    expect(encoded.byteSize, 40);
    expect(encoded.size, pixels.size);
    expect(encoded.bytes, isNull);
  });

  test(
    'a native error keeps its code; without a native side it is typed too',
    () async {
      Future<EncodedPixels> encode() => const PlatformPixelEncoder$VM({
        StillFormat.png,
      }).encode(pixels, format: StillFormat.png);
      Matcher failsWith(String code) => throwsA(
        isA<PixelEncodeFailed>().having((error) => error.code, 'code', code),
      );

      messenger.setMockMethodCallHandler(
        CaptureChannel.methods,
        (call) async => throw PlatformException(code: 'unwritable'),
      );
      await expectLater(encode(), failsWith(PixelEncodeFailed.unwritable));

      messenger.setMockMethodCallHandler(CaptureChannel.methods, null);
      await expectLater(encode(), failsWith('noNativeSide'));
    },
  );
}
