import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Sound files made by the tests.
abstract final class TestSamples {
  /// No sound file.
  static final Uint8List text = Uint8List.fromList(
    'not a sound at all'.codeUnits,
  );

  /// A WAV file: a tone of [frames] 16-bit samples in one channel, 48 000 a
  /// second. A twentieth of a second unless told otherwise.
  static Uint8List wav({int frames = 2400}) {
    final file = ByteData(44 + frames * 2);
    void text(int at, String text) {
      for (final (i, unit) in text.codeUnits.indexed) {
        file.setUint8(at + i, unit);
      }
    }

    text(0, 'RIFF');
    file.setUint32(4, 36 + frames * 2, Endian.little);
    text(8, 'WAVEfmt ');
    file
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, 1, Endian.little)
      ..setUint32(24, 48000, Endian.little)
      ..setUint32(28, 96000, Endian.little)
      ..setUint16(32, 2, Endian.little)
      ..setUint16(34, 16, Endian.little);
    text(36, 'data');
    file.setUint32(40, frames * 2, Endian.little);
    for (var i = 0; i < frames; i++) {
      final value = math.sin(i * 2 * math.pi * 440 / 48000) * 8000;
      file.setInt16(44 + i * 2, value.round(), Endian.little);
    }
    return file.buffer.asUint8List();
  }
}

/// An [AssetBundle] of [files].
final class TestAssets extends CachingAssetBundle {
  TestAssets(this.files);

  final Map<String, Uint8List> files;

  @override
  Future<ByteData> load(String key) async => switch (files[key]) {
    final file? => ByteData.sublistView(file),
    null => throw FlutterError('no asset $key'),
  };
}
