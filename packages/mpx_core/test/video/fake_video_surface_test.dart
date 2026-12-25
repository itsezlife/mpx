import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

void main() {
  VideoSurfaceContract.run(() {
    // Opened by the first settle, so what is asked before it must be kept.
    final fake = FakeVideoSurface(
      autoReady: false,
      effects: FakeVideoEffectChain(),
    );
    final unplayable = FakeVideoSurface(autoReady: false);
    return VideoSurfaceHarness(
      surface: fake,
      size: fake.size,
      release: fake.release,
      unplayable: unplayable,
      settle: () async {
        await Future<void>.delayed(Duration.zero);
        fake
          ..open()
          ..advance(const Duration(milliseconds: 100));
        unplayable.fail();
      },
    );
  });

  group('FakeVideoSurface', () {
    test('opens by itself, or when the test says', () async {
      final alone = FakeVideoSurface();
      expect(alone.state.value, const VideoSurfaceState.loading());
      await pumpEventQueue();
      expect(alone.state.value, isA<VideoSurfaceState$Ready>());

      final fake = FakeVideoSurface(autoReady: false);
      await pumpEventQueue();
      expect(fake.state.value, const VideoSurfaceState.loading());

      fake.open();
      expect(
        fake.state.value,
        VideoSurfaceState.ready(size: fake.size, duration: fake.duration),
      );
    });

    test('a seek while playing stays inside the loop', () {
      final range = VideoTrim(
        const Duration(seconds: 10),
        const Duration(seconds: 20),
      );
      final fake = FakeVideoSurface(autoReady: false)
        ..open()
        ..setLoop(range)
        ..play()
        ..seekTo(const Duration(seconds: 30));

      expect(fake.position, range.end);
      expect(fake.seeks, [const Duration(seconds: 30)]);
    });

    testWidgets('its picture fills the box', (tester) async {
      final fake = FakeVideoSurface(autoReady: false);
      await tester.pumpWidget(
        Center(
          child: SizedBox(
            width: 160,
            height: 90,
            child: Builder(builder: fake.buildPicture),
          ),
        ),
      );

      expect(
        tester.getSize(find.byKey(FakeVideoSurface.pictureKey)),
        const Size(160, 90),
      );
    });
  });
}
