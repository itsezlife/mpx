import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player_example/local_media.dart';
import 'package:mpx_ui/mpx_ui.dart';

/// The effect chain of the platform's own player, held to the formulas in
/// Dart over the frame the frame reader gives for the same time: what an
/// editor draws itself while the video is paused.
///
/// Nothing here names a platform; where the player has no chain the tests are
/// skipped. The app must stay in front: in the background nothing is drawn.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late LocalMedia media;

  setUpAll(() async => media = await LocalMedia.start());
  tearDownAll(() => media.close());

  PlayerPool poolOf([PlayerBudget budget = const PlayerBudget()]) {
    final pool = PlayerPool(backend: media.backend, budget: budget);
    addTearDown(pool.dispose);
    return pool;
  }

  bool isMissing() {
    if (media.backend.effects != AdjustSupport.none) return false;
    markTestSkipped('the player has no effect chain here');
    return true;
  }

  // The middle of frame [number] of a clip of 25 frames a second.
  Duration at(int number) => Duration(milliseconds: number * 40 + 20);

  Future<_Shown> show(
    WidgetTester tester,
    MediaKey key, {
    PlayerPool? pool,
    Size size = const Size(320, 180),
  }) async {
    final shown = _Shown(
      tester,
      PlayerVideoSurface(pool: pool ?? poolOf(), key: key, effects: true),
      size,
    );
    addTearDown(shown.surface.release);
    await shown.mount();
    return shown;
  }

  VideoEffectChainContract.run(() async {
    final surface = PlayerVideoSurface(
      pool: poolOf(),
      key: LocalMedia.tones,
      effects: true,
    );
    final chain = surface.effects;
    if (chain != null) {
      return VideoEffectChainHarness(chain: chain, release: surface.release);
    }
    surface.release();
    final missing = FakeVideoEffectChain(support: AdjustSupport.none);
    return VideoEffectChainHarness(chain: missing, release: missing.release);
  });

  // The clip with sound names no colour space; it is not a smooth one, so it
  // is looked at untouched only.
  for (final (name, key, size) in [
    ('BT.709', LocalMedia.tones, const Size(320, 180)),
    ('turned', LocalMedia.tonesTurned, const Size(180, 320)),
    ('no named space', LocalMedia.clip, const Size(256, 144)),
  ]) {
    testWidgets('an untouched chain shows the frames as they are: $name', (
      tester,
    ) async {
      if (isMissing()) return;
      final shown = await show(tester, key, size: size);
      for (final number in [0, 31, 60]) {
        shown.surface.seekTo(at(number));
        await shown.expectShows(at(number), null, name);
      }
    });
  }

  testWidgets('each tool is the formula, on the frame of a seek while '
      'paused', (tester) async {
    if (isMissing()) return;
    final shown = await show(tester, LocalMedia.tones);
    var number = 0;
    for (final MapEntry(key: name, value: adjust)
        in VideoToneParity.cases.entries) {
      number = (number + 7) % 70;
      shown.surface.effects!.setAdjust(adjust);
      shown.surface.seekTo(at(number));
      await shown.expectShows(at(number), adjust, name);
      final frame = await shown.frameAt(at(number));
      expect(
        VideoToneParity.missing(
          await shown.picture(),
          frame: frame,
          expected: VideoToneParity.expected(frame, adjust),
        ),
        lessThan(0.1),
        reason: '$name is drawn at all',
      );
    }
  });

  testWidgets('a turned video is drawn upright, its vignette too', (
    tester,
  ) async {
    if (isMissing()) return;
    final shown = await show(
      tester,
      LocalMedia.tonesTurned,
      size: const Size(180, 320),
    );
    for (final (number, name) in [(10, 'vignette 1.0'), (40, 'all together')]) {
      final adjust = VideoToneParity.cases[name]!;
      shown.surface.effects!.setAdjust(adjust);
      shown.surface.seekTo(at(number));
      await shown.expectShows(at(number), adjust, 'turned, $name');
    }
  });

  testWidgets('the first frame has the values set before it', (tester) async {
    if (isMissing()) return;
    final surface = PlayerVideoSurface(
      pool: poolOf(),
      key: LocalMedia.tones,
      effects: true,
    );
    addTearDown(surface.release);
    final adjust = VideoToneParity.cases['all together']!;
    surface.effects!.setAdjust(adjust);
    final shown = _Shown(tester, surface, const Size(320, 180));
    await shown.mount();
    await shown.expectShows(Duration.zero, adjust, 'first frame');
  });

  testWidgets('values change while it plays, and go again', (tester) async {
    if (isMissing()) return;
    final shown = await show(tester, LocalMedia.tones);
    final surface = shown.surface..setMuted(muted: true);
    for (final adjust in [
      VideoToneParity.cases['exposure 0.8'],
      VideoToneParity.cases['curves of the channels'],
      null,
    ]) {
      surface.play();
      await shown.wait(400);
      surface.effects!.setAdjust(adjust);
      await shown.wait(400);
      surface.pause();
      await shown.wait(300);
      await shown.expectShows(
        surface.position,
        adjust,
        'while playing',
        around: _aroundPause,
      );
    }
  });

  testWidgets('values changed while paused are there when it plays', (
    tester,
  ) async {
    if (isMissing()) return;
    final shown = await show(tester, LocalMedia.tones);
    final adjust = VideoToneParity.cases['contrast 0.8']!;
    shown.surface
      ..setMuted(muted: true)
      ..seekTo(at(5));
    await shown.expectShows(at(5), null, 'before');
    shown.surface.effects!.setAdjust(adjust);
    await shown.wait(200);
    shown.surface.play();
    await shown.wait(500);
    shown.surface.pause();
    await shown.wait(300);
    await shown.expectShows(
      shown.surface.position,
      adjust,
      'after a pause',
      around: _aroundPause,
    );
  });

  testWidgets('a player made anew after the budget took it draws the '
      'values', (tester) async {
    if (isMissing()) return;
    final pool = poolOf(const PlayerBudget(prepared: 0));
    final shown = await show(tester, LocalMedia.tones, pool: pool);
    final adjust = VideoToneParity.cases['warmth 0.8']!;
    shown.surface.effects!.setAdjust(adjust);
    shown.surface.seekTo(at(20));
    await shown.expectShows(at(20), adjust, 'before');

    final other = pool.lease(LocalMedia.clip)
      ..setVolume(0)
      ..play();
    await shown.wait(600);
    final watched = pool.lease(LocalMedia.tones);
    addTearDown(watched.release);
    expect(watched.state.value.holdsEngine, isFalse, reason: 'taken away');
    other
      ..pause()
      ..release();

    shown.surface.seekTo(at(30));
    await shown.expectShows(at(30), adjust, 'made anew');
  });

  testWidgets('a player that plays without a chain gets one', (tester) async {
    if (isMissing()) return;
    final pool = poolOf();
    final viewer = pool.lease(LocalMedia.tones)
      ..setVolume(0)
      ..play();
    addTearDown(viewer.release);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    final shown = await show(tester, LocalMedia.tones, pool: pool);
    final adjust = VideoToneParity.cases['saturation -0.6']!;
    shown.surface
      ..pause()
      ..effects!.setAdjust(adjust)
      ..seekTo(at(33));
    await shown.expectShows(at(33), adjust, 'taken over');
  });

  testWidgets('a picture that begins later than its sound', (tester) async {
    if (isMissing()) return;
    for (final (name, key, first) in [
      ('listed', LocalMedia.late, 500),
      ('unlisted', LocalMedia.lateUnlisted, 67),
    ]) {
      final shown = await show(tester, key);
      final surface = shown.surface..setMuted(muted: true);
      // The flash, and the grey around it.
      for (final offset in [700, 1010, 1200]) {
        final position = Duration(milliseconds: first + offset);
        surface.seekTo(position);
        await shown.expectShows(position, null, 'late, $name, $offset');
      }
      surface
        ..seekTo(Duration.zero)
        ..play();
      await shown.wait(1000);
      expect(surface.state.value, isA<VideoSurfaceState$Ready>(), reason: name);
      expect(
        surface.position,
        greaterThan(Duration(milliseconds: first)),
        reason: name,
      );
      surface.release();
    }
  });

  // The first frame is the one a platform may bring to SDR in its own way.
  testWidgets('an HDR video is changed in SDR, its first frame too', (
    tester,
  ) async {
    if (isMissing()) return;
    final adjust = VideoToneParity.cases['all together']!;
    for (final (name, start, value) in [
      ('untouched', Duration.zero, null),
      ('untouched, sought at once', at(25), null),
      ('changed', at(25), adjust),
    ]) {
      final surface = PlayerVideoSurface(
        pool: poolOf(),
        key: LocalMedia.tonesHdr,
        effects: true,
      );
      surface.effects!.setAdjust(value);
      if (start > Duration.zero) surface.seekTo(start);
      final shown = _Shown(tester, surface, const Size(320, 180));
      await shown.mount();
      await shown.expectShows(start, value, 'hdr, $name');
      surface.seekTo(at(10));
      await shown.expectShows(at(10), value, 'hdr, $name, later');
      surface.release();
    }
  });
}

/// The frame a pause stops on is near the position told, not always at it.
final _aroundPause = [
  for (var frame = -5; frame <= 5; frame++) Duration(milliseconds: frame * 40),
];

/// A surface on the screen, pixel for pixel.
final class _Shown {
  _Shown(this._tester, this.surface, this._size);

  final WidgetTester _tester;
  final PlayerVideoSurface surface;
  final Size _size;
  final GlobalKey _boundary = GlobalKey();

  Future<void> mount() => _tester.pumpWidget(
    Center(
      child: RepaintBoundary(
        key: _boundary,
        child: SizedBox.fromSize(
          size: _size,
          child: Builder(builder: surface.buildPicture),
        ),
      ),
    ),
  );

  Future<void> wait(int milliseconds) async {
    for (var waited = 0; waited < milliseconds; waited += 50) {
      await _tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<PixelImage> picture() async {
    final object =
        _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await object.toImage();
    final pixels = await PixelImage.read(image);
    image.dispose();
    return pixels;
  }

  Future<PixelImage> frameAt(Duration position) async {
    final frame = (await surface.frames.frameAt(position))!;
    final pixels = await PixelImage.read(frame.image);
    frame.dispose();
    return pixels;
  }

  /// The picture is the formula of [adjust] over the frame of [position], or
  /// of one [around] it.
  Future<void> expectShows(
    Duration position,
    AdjustPart? adjust,
    String reason, {
    List<Duration> around = const [Duration.zero],
  }) async => expectPicture([
    for (final offset in around)
      VideoToneParity.expected(await frameAt(position + offset), adjust),
  ], reason);

  /// The picture becomes one of [expected] in a while.
  Future<void> expectPicture(List<PixelImage> expected, String reason) async {
    var best = double.infinity;
    for (var i = 0; i < 40; i++) {
      await wait(50);
      final shown = await picture();
      for (final image in expected) {
        final difference = VideoToneParity.difference(shown, image);
        if (difference < best) best = difference;
      }
      if (best <= VideoToneParity.tolerance) break;
    }
    debugPrint('EFFECT_CHAIN $reason: ${best.toStringAsFixed(2)}');
    expect(best, lessThanOrEqualTo(VideoToneParity.tolerance), reason: reason);
  }
}
