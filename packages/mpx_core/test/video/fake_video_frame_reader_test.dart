import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

void main() {
  for (final size in const [
    MediaDimensions(1280, 720),
    MediaDimensions(270, 480),
  ]) {
    group('of a $size video', () {
      VideoFrameReaderContract.run(() {
        final fake = FakeVideoFrameReader(size: size);
        return VideoFrameReaderHarness(
          reader: fake,
          size: fake.size,
          duration: fake.duration,
          frameDuration: fake.frameDuration,
          release: fake.release,
          unreadable: FakeVideoFrameReader()
            ..failure = const VideoFrameFailed(VideoFrameFailed.unreadable),
        );
      });
    });
  }

  test('a frame is drawn in the colour of its time', () async {
    final fake = FakeVideoFrameReader(size: const MediaDimensions(4, 2));
    final frame = await fake.frameAt(const Duration(seconds: 2));
    addTearDown(frame!.dispose);

    // The fiftieth frame of 40 ms.
    expect(fake.colorAt(const Duration(seconds: 2)).toARGB32(), 0xFF000032);
    expect((await PixelImage.read(frame.image)).rgba.take(4), [
      0,
      0,
      0x32,
      255,
    ]);
  });

  test('a nearby frame is the keyframe before', () async {
    final frame = await FakeVideoFrameReader().frameAt(
      const Duration(milliseconds: 2900),
      maxSide: 8,
      precision: VideoFramePrecision.nearby,
    );
    addTearDown(frame!.dispose);

    expect(frame.time, const Duration(seconds: 2));
  });

  test('held requests wait, and are recorded', () async {
    final fake = FakeVideoFrameReader()..hold = true;
    final waiting = fake.frameAt(const Duration(seconds: 1), maxSide: 8);
    await pumpEventQueue();
    expect(fake.requests.single.isDone, isFalse);
    expect(fake.requests.single.position, const Duration(seconds: 1));
    expect(fake.requests.single.maxSide, 8);

    fake.answerHeld();
    (await waiting)!.dispose();
    expect(fake.requests.single.isDone, isTrue);
  });
}
