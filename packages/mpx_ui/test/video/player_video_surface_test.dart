import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart'
    show VideoSurfaceContract, VideoSurfaceHarness;
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';

const _clip = MediaKey.remote('clip');
const _broken = MediaKey.remote('broken');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakePlayerBackend backend;
  late PlayerPool pool;

  void open({bool autoPrepare = true}) {
    backend = FakePlayerBackend(
      duration: const Duration(seconds: 6),
      unplayable: {_broken},
      autoPrepare: autoPrepare,
    );
    pool = PlayerPool(backend: backend);
    addTearDown(pool.dispose);
  }

  FakePlayerEngine engine() => backend.latestFor(_clip)!;

  for (final effects in [false, true]) {
    group(effects ? 'with an effect chain' : 'without one', () {
      VideoSurfaceContract.run(() {
        open();
        final surface = PlayerVideoSurface(
          pool: pool,
          key: _clip,
          effects: effects,
        );
        // The surface waits out the loop on real time, scaled by the speed: a
        // fast player keeps the suite short.
        const speed = 8.0;
        const step = Duration(milliseconds: 40);
        final speeding = pool.lease(_clip)..setSpeed(speed);
        addTearDown(speeding.release);
        return VideoSurfaceHarness(
          surface: surface,
          size: const MediaDimensions(1280, 720),
          settle: () async {
            await Future<void>.delayed(step);
            for (final engine in backend.live) {
              engine.advance(step);
            }
          },
          release: surface.release,
          unplayable: PlayerVideoSurface(pool: pool, key: _broken),
        );
      });
    });
  }

  // Runs [seconds] of playback in steps of a frame.
  Future<void> play(WidgetTester tester, double seconds) async {
    const step = Duration(milliseconds: 20);
    for (var ms = 0; ms < seconds * 1000; ms += step.inMilliseconds) {
      engine().advance(step);
      await tester.pump(step);
    }
  }

  PlayerVideoSurface surfaceOf(WidgetTester tester) {
    final surface = PlayerVideoSurface(pool: pool, key: _clip);
    addTearDown(surface.release);
    return surface;
  }

  testWidgets('takes over a player that shows, where it is, and gives its '
      'settings back', (tester) async {
    open();
    final viewer = pool.lease(_clip)
      ..setVolume(0.4)
      ..play();
    await tester.pump();
    engine().advance(const Duration(seconds: 2));

    final surface = PlayerVideoSurface(pool: pool, key: _clip);
    await tester.pump();
    expect(surface.position, const Duration(seconds: 2));
    expect(surface.state.value.playing, isTrue);
    expect(viewer.state.value.looping, isTrue);
    expect(backend.created, hasLength(1));

    surface.setMuted(muted: true);
    expect(viewer.state.value.volume, 0);
    surface.setMuted(muted: false);
    expect(viewer.state.value.volume, 0.4);

    surface
      ..setMuted(muted: true)
      ..release();
    expect(viewer.state.value.volume, 0.4);
    expect(viewer.state.value.looping, isFalse);
    expect(viewer.state.value.playing, isTrue);
    viewer.release();
  });

  testWidgets('has an effect chain only when asked for one', (tester) async {
    open();
    final plain = surfaceOf(tester);
    await tester.pump();
    expect(plain.effects, isNull);
    expect(engine().hasEffects, isFalse);
  });

  testWidgets('with a chain it takes over a player that shows, where it is, '
      'and leaves its picture untouched', (tester) async {
    open();
    final viewer = pool.lease(_clip)
      ..attachView()
      ..setVolume(0.4)
      ..play();
    await tester.pump();
    engine().advance(const Duration(seconds: 2));

    final surface = PlayerVideoSurface(pool: pool, key: _clip, effects: true);
    await tester.pump();
    expect(engine().hasEffects, isTrue);
    expect(engine().preparedFrom, const Duration(seconds: 2));
    expect(surface.state.value.playing, isTrue);
    expect(viewer.state.value.volume, 0.4);

    final adjust = AdjustPart(values: const {AdjustTool.fade: 0.5});
    surface.effects!.setAdjust(adjust);
    expect(engine().adjust, adjust);

    surface.release();
    expect(engine().adjust, isNull);
    expect(engine().isDisposed, isFalse);
    expect(viewer.state.value.playing, isTrue);
    expect(viewer.state.value.looping, isFalse);
    viewer.release();
  });

  testWidgets('a player that was silent has sound here until muted', (
    tester,
  ) async {
    open();
    final feed = pool.lease(_clip)..setVolume(0);
    surfaceOf(tester);
    await tester.pump();

    expect(feed.state.value.volume, 1);
    feed.release();
  });

  testWidgets('a player that failed before is tried again', (tester) async {
    open();
    final viewer = pool.lease(_clip)..prepare();
    await tester.pump();
    engine().fail('gone');

    final surface = surfaceOf(tester);
    expect(surface.state.value, const VideoSurfaceState.loading());
    await tester.pump();
    expect(surface.state.value, isA<VideoSurfaceState$Ready>());
    viewer.release();
  });

  testWidgets('a loop up to the end of the video never ends the pass', (
    tester,
  ) async {
    open();
    final surface = surfaceOf(tester);
    await tester.pump();
    surface
      ..setLoop(VideoTrim(const Duration(seconds: 4), const Duration(days: 1)))
      ..play();
    final phases = <PlayerPhase>{};
    engine().state.addListener(() => phases.add(engine().state.value.phase));

    await play(tester, 5);

    expect(phases, isNot(contains(PlayerPhase.ended)));
    expect(surface.position, greaterThanOrEqualTo(const Duration(seconds: 4)));
    expect(pool.soundOwner, _clip);
    surface.pause();
  });

  testWidgets('a player that ends before its loop does starts the loop '
      'again', (tester) async {
    open();
    final surface = surfaceOf(tester);
    await tester.pump();
    surface
      ..setLoop(VideoTrim(const Duration(seconds: 4), const Duration(days: 1)))
      ..play();
    // At once: no time passes for the surface to turn it round first.
    engine().advance(const Duration(seconds: 3));
    await tester.pump();

    expect(engine().state.value.phase, PlayerPhase.ready);
    expect(surface.position, const Duration(seconds: 4));
    expect(surface.state.value.playing, isTrue);
    surface.pause();
  });

  testWidgets('a stalled player is waited for, not turned round', (
    tester,
  ) async {
    open();
    final surface = surfaceOf(tester);
    await tester.pump();
    surface
      ..setLoop(VideoTrim(Duration.zero, const Duration(seconds: 2)))
      ..play();
    await play(tester, 1);
    engine().stall();
    await tester.pump(const Duration(seconds: 5));
    expect(surface.position, const Duration(seconds: 1));
    expect(surface.state.value.playing, isTrue);

    engine().resume();
    await play(tester, 1.5);
    expect(surface.position, lessThan(const Duration(seconds: 1)));
    surface.pause();
  });

  testWidgets('playing at the end of the video starts it again', (
    tester,
  ) async {
    open();
    final surface = surfaceOf(tester);
    await tester.pump();
    surface
      ..seekTo(const Duration(days: 1))
      ..play();

    expect(surface.position, Duration.zero);
    surface.pause();
  });

  testWidgets('comes back to a player the pool let go', (tester) async {
    open();
    final surface = surfaceOf(tester);
    await tester.pump();
    surface.seekTo(const Duration(seconds: 3));
    final let = engine();
    // Others take every engine the budget has.
    pool.budget = const PlayerBudget(prepared: 0);
    final other = pool.lease(const MediaKey.remote('other'))..play();
    await tester.pump();
    expect(let.isDisposed, isTrue);
    expect(surface.state.value, isA<VideoSurfaceState$Ready>());
    expect(surface.position, const Duration(seconds: 3));

    other.release();
    surface.seekTo(const Duration(seconds: 4));
    await tester.pump();
    expect(engine().isDisposed, isFalse);
    expect(engine().position, const Duration(seconds: 4));
  });

  testWidgets('the picture fills its box, and shows nothing before the first '
      'frame', (tester) async {
    open(autoPrepare: false);
    final surface = surfaceOf(tester);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 320,
            height: 200,
            child: Builder(builder: surface.buildPicture),
          ),
        ),
      ),
    );
    expect(find.byType(Texture), findsNothing);
    expect(surface.state.value, const VideoSurfaceState.loading());

    engine().completePrepare();
    await tester.pump();
    final box = tester.renderObject<RenderBox>(find.byType(Texture));
    final shown = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    expect(shown.size, const Size(320, 200));

    surface.release();
    await tester.pumpWidget(Builder(builder: surface.buildPicture));
    expect(find.byType(Texture), findsNothing);
  });

  testWidgets('leaves nothing behind once released', (tester) async {
    open();
    final surface = surfaceOf(tester);
    await tester.pump();
    surface
      ..setLoop(VideoTrim(Duration.zero, const Duration(seconds: 1)))
      ..play()
      ..release()
      ..release();

    // A pending timer would fail the test.
    expect(engine().state.value.playing, isFalse);
    expect(backend.frameReaders.single.isReleased, isTrue);
    expect(surface.effects, isNull);
  });
}
