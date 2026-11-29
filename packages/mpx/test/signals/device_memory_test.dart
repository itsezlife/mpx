import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx/mpx.dart';

const _mib = 1024 * 1024;
const _channel = MethodChannel('dev.mpx.device_memory');

void _answer(Object? Function(MethodCall call) answer) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_channel, (call) async => answer(call));
  addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeviceMemory.read', () {
    test('takes a memory class as the memory granted to the app', () async {
      _answer(
        (call) => {
          'memoryClass': 256 * _mib,
          'physical': 8192 * _mib,
          'lowRam': false,
        },
      );

      final memory = await DeviceMemory.read();

      expect(memory.memoryClassBytes, 256 * _mib);
      expect(memory.physicalBytes, 8192 * _mib);
      expect(memory.appBytes, 256 * _mib);
      expect(memory.lowRam, isFalse);
    });

    test('without a memory class, grants the app the share of physical '
        'memory a phone class gives', () async {
      _answer((call) => {'physical': 6144 * _mib});

      final memory = await DeviceMemory.read();

      expect(memory.memoryClassBytes, isNull);
      expect(memory.appBytes, 6144 * _mib ~/ DeviceMemory.physicalPerApp);
    });

    test('reads a device short of memory', () async {
      _answer(
        (call) => {
          'memoryClass': 128 * _mib,
          'physical': 2048 * _mib,
          'lowRam': true,
        },
      );

      expect((await DeviceMemory.read()).lowRam, isTrue);
    });

    test('a platform without the native side reads unknown', () async {
      expect(await DeviceMemory.read(), DeviceMemory.unknown);
      expect(DeviceMemory.unknown.appBytes, isNull);
    });

    test('a reading the sides disagree on throws, naming the field', () async {
      _answer((call) => {'physical': 'lots'});

      expect(
        DeviceMemory.read,
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('physical'),
          ),
        ),
      );
    });
  });

  group('DeviceMemoryCodec', () {
    test('round-trips a reading', () {
      const codec = DeviceMemoryCodec();
      const memory = DeviceMemory(
        memoryClassBytes: 512 * _mib,
        physicalBytes: 12288 * _mib,
        lowRam: true,
      );

      expect(codec.decode(codec.encode(memory)), memory);
      expect(
        codec.decode(codec.encode(DeviceMemory.unknown)),
        DeviceMemory.unknown,
      );
    });
  });
}
