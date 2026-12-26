import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

void main() {
  OggOpusCodecHarness harness() => OggOpusCodecHarness(
    codec: FakeOggOpusCodec(),
    unavailable: FakeOggOpusCodec(isAvailable: false),
  );
  OggOpusCodecContract.run(harness);
  OggOpusCodecContract.runEditing(harness);

  test('records what was asked and fails when told to', () async {
    final codec = FakeOggOpusCodec();
    const settings = OggOpusSettings(bitrate: 32000);
    await codec.startEncoder(settings);
    expect(codec.encoders, [settings]);

    codec.failure = const OggOpusFailed(OggOpusFailed.codec);
    await expectLater(
      codec.startEncoder(settings),
      throwsA(same(codec.failure)),
    );
    await expectLater(
      codec.openDecoder(Uint8List(0)),
      throwsA(same(codec.failure)),
    );
  });

  test('settings are values', () {
    const settings = OggOpusSettings(bitrate: 32000);
    expect(settings, const OggOpusSettings(bitrate: 32000));
    expect(settings, isNot(const OggOpusSettings(bitrate: 30720)));
    expect(
      settings,
      isNot(
        const OggOpusSettings(
          bitrate: 32000,
          pageDuration: Duration(milliseconds: 20),
        ),
      ),
    );
  });
}
