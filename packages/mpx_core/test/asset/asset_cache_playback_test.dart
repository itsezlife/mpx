import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

const _key = MediaKey.remote('anim-1');
const _small = AssetSpec(pixelWidth: 100, pixelHeight: 100);
const _large = AssetSpec(pixelWidth: 512, pixelHeight: 512);
const _plays = AssetProfile(animate: true);

Duration _ms(int ms) => Duration(milliseconds: ms);

void main() {
  late FakeAssetProducer producer;
  late ManualPlaybackTickSource ticks;
  late AssetCacheScope scope;

  setUp(() {
    producer = FakeAssetProducer();
    ticks = ManualPlaybackTickSource();
    scope = AssetCacheScope(
      producer: producer,
      clock: PlaybackClock(ticks: ticks),
    );
  });
  tearDown(() => scope.dispose());

  AssetBinding animated({
    AssetSpec spec = _large,
    AssetProfile profile = _plays,
    MediaKey key = _key,
  }) {
    final binding = scope.attach(key, spec, profile);
    producer.last.advance(
      AssetStage.full,
      tier: AssetTier.animated,
      animated: true,
    );
    return binding;
  }

  group('advancePlayback', () {
    test('hands the paintable the context a paint would, without painting', () {
      final binding = scope.attach(_key, _large, _plays);
      final paintable = producer.last.advance(
        AssetStage.full,
        tier: AssetTier.animated,
        animated: true,
      );

      binding.advancePlayback();

      expect(paintable.paints, isEmpty);
      expect(paintable.advances, hasLength(1));
      final context = paintable.advances.single;
      expect(context.animate, isTrue);
      expect(context.loop, isTrue);
    });

    test('a profile that does not animate advances nothing', () {
      final binding = scope.attach(_key, _large, const AssetProfile());
      final paintable = producer.last.advance(AssetStage.full, animated: true);

      binding.advancePlayback();

      expect(paintable.advances.single.animate, isFalse);
    });

    test(
      'a detached binding advances the placeholder, not its old paintable',
      () {
        final binding = scope.attach(_key, _large, _plays);
        final paintable = producer.last.advance(
          AssetStage.full,
          tier: AssetTier.animated,
          animated: true,
        );
        binding.detach();

        binding.advancePlayback();

        expect(paintable.advances, isEmpty);
      },
    );
  });

  group('gating: profile animate AND visible', () {
    test('an animated binding plays and asks the engine for frames', () {
      final binding = animated();

      expect(binding.isPlaying, isTrue);
      expect(ticks.isRunning, isTrue);
    });

    test('a profile that does not animate costs no ticks', () {
      final binding = animated(profile: const AssetProfile());

      expect(binding.isPlaying, isFalse);
      expect(ticks.isRunning, isFalse);
    });

    test('a still paintable costs no ticks even for an animating profile', () {
      final binding = scope.attach(_key, _large, _plays);
      producer.last.advance(AssetStage.full);

      expect(binding.isPlaying, isFalse);
      expect(ticks.isRunning, isFalse);
    });

    test('nothing plays before the animated stage exists', () {
      final binding = scope.attach(_key, _large, _plays);
      producer.last.advance(AssetStage.placeholder);

      expect(binding.isPlaying, isFalse);
    });

    test('an invisible binding stays attached but is not advanced', () {
      final binding = animated();

      binding.visible = false;

      expect(binding.isPlaying, isFalse);
      expect(ticks.isRunning, isFalse);
      expect(scope.isAttached(_key, _large), isTrue);

      binding.visible = true;
      expect(binding.isPlaying, isTrue);
      expect(ticks.isRunning, isTrue);
    });

    test('detaching stops the ticks', () {
      final binding = animated();

      binding.detach();

      expect(ticks.isRunning, isFalse);
    });
  });

  group('a held binding', () {
    void paint(AssetBinding binding) {
      final recorder = PictureRecorder();
      binding.paint(Canvas(recorder), const Rect.fromLTWH(0, 0, 8, 8));
      recorder.endRecording().dispose();
    }

    test('leaves the clock but stays shown, and keeps its frame', () {
      final binding = animated();
      final paintable = binding.paintable as FakeAssetPaintable;

      binding.held = true;

      expect(binding.isPlaying, isFalse);
      expect(ticks.isRunning, isFalse);
      expect(binding.visible, isTrue);
      expect(paintable.keepsFrame, isTrue);

      binding.held = false;

      expect(binding.isPlaying, isTrue);
      expect(ticks.isRunning, isTrue);
      expect(paintable.keepsFrame, isFalse);
    });

    test('paints at the time it was held, while the clock moves on', () {
      final binding = animated();
      final other = animated(key: const MediaKey.remote('anim-2'));
      final paintable = binding.paintable as FakeAssetPaintable;
      ticks.tick(_ms(16));

      binding.held = true;
      ticks.tick(_ms(400));
      paint(binding);

      expect(other.isPlaying, isTrue);
      expect(paintable.paints.single.context.time, _ms(16));
      // It still animates: a paintable keeps asking for the frame it is on.
      expect(paintable.paints.single.context.animate, isTrue);

      binding.held = false;
      paint(binding);
      expect(paintable.paints.last.context.time, _ms(400));
    });

    test('painted while hidden, it paints at the time it hid', () {
      final binding = animated();
      final other = animated(key: const MediaKey.remote('anim-2'));
      final paintable = binding.paintable as FakeAssetPaintable;
      ticks.tick(_ms(16));

      binding.visible = false;
      ticks.tick(_ms(400));
      paint(binding);

      expect(other.isPlaying, isTrue);
      expect(paintable.paints.single.context.time, _ms(16));

      binding.visible = true;
      paint(binding);
      expect(paintable.paints.last.context.time, _ms(400));
    });

    test('tells the paintable its playback resumed when the hold ends, so '
        'the time the clock ran meanwhile is not played', () {
      final binding = animated();
      final other = animated(key: const MediaKey.remote('anim-2'));
      final paintable = binding.paintable as FakeAssetPaintable;
      ticks.tick(_ms(16));
      final before = paintable.resumes;

      binding.held = true;
      ticks.tick(_ms(316)); // the clock runs on for the other binding
      expect(other.isPlaying, isTrue);
      expect(paintable.resumes, before, reason: 'not while held');

      binding.held = false;
      expect(paintable.resumes, before + 1);
    });

    test('a second binding that starts while one plays is no resume', () {
      final a = animated();
      final paintable = a.paintable as FakeAssetPaintable;
      final before = paintable.resumes;

      scope.attach(_key, _large, _plays);

      expect(paintable.resumes, before);
    });

    test('the paintable of an entry is kept while any of its bindings is '
        'held', () {
      final a = animated();
      final b = scope.attach(_key, _large, _plays);
      final paintable = a.paintable as FakeAssetPaintable;

      a.held = true;
      b.held = true;
      a.held = false;
      expect(paintable.keepsFrame, isTrue);

      b.held = false;
      expect(paintable.keepsFrame, isFalse);
    });

    test('a better stage that lands while held is kept in its place', () {
      final binding = scope.attach(_key, _large, _plays);
      final first = producer.last.advance(
        AssetStage.firstFrame,
        tier: AssetTier.animated,
        animated: true,
      );
      binding.held = true;
      expect(first.keepsFrame, isTrue);

      final full = producer.last.advance(
        AssetStage.full,
        tier: AssetTier.animated,
        animated: true,
      );

      expect(full.keepsFrame, isTrue);
      expect(binding.isPlaying, isFalse);
    });

    test('detaching a held binding lets go of its frame', () {
      final binding = animated();
      final paintable = binding.paintable as FakeAssetPaintable;
      binding.held = true;

      binding.detach();

      expect(paintable.keepsFrame, isFalse);
    });
  });

  group('leaving the screen', () {
    test('the paintable hears when the last binding that shows it hides', () {
      final a = animated();
      final b = scope.attach(_key, _large, _plays);
      final paintable = a.paintable as FakeAssetPaintable;

      a.visible = false;
      expect(paintable.departures, 0, reason: 'b still shows it');

      b.visible = false;
      expect(paintable.departures, 1);

      b.visible = true;
      b.visible = false;
      expect(paintable.departures, 2, reason: 'once per departure');
    });

    test('the paintable hears when the last binding detaches', () {
      final a = animated();
      final b = scope.attach(_key, _large, _plays);
      final paintable = a.paintable as FakeAssetPaintable;

      a.detach();
      expect(paintable.departures, 0);

      b.detach();
      expect(paintable.departures, 1);
    });

    test('a hidden binding that detaches is no second departure', () {
      final binding = animated();
      final paintable = binding.paintable as FakeAssetPaintable;

      binding.visible = false;
      binding.detach();

      expect(paintable.departures, 1);
    });

    test('a held binding that hides leaves its frame kept, and the paintable '
        'decides', () {
      final binding = animated();
      final paintable = binding.paintable as FakeAssetPaintable;

      binding
        ..held = true
        ..visible = false;

      expect(paintable.keepsFrame, isTrue);
      expect(paintable.departures, 1);
    });
  });

  group('the shared clock', () {
    test('a tick signals every playing binding, once per frame', () {
      final a = animated();
      final b = animated(key: const MediaKey.remote('anim-2'));
      var heardA = 0;
      var heardB = 0;
      a.addListener(() => heardA++);
      b.addListener(() => heardB++);

      ticks.tick(_ms(16));

      expect(heardA, 1);
      expect(heardB, 1);
    });

    test('painting uses the time of the last tick', () {
      final binding = animated();
      final paintable = binding.paintable as FakeAssetPaintable;
      ticks.tick(_ms(48));

      final recorder = PictureRecorder();
      binding.paint(Canvas(recorder), const Rect.fromLTWH(0, 0, 8, 8));
      recorder.endRecording().dispose();

      expect(paintable.paints.single.context.time, _ms(48));
    });

    test('a profile that does not animate paints at one time, however the '
        'clock moves, so it shows one frame', () {
      // Something else keeps the clock running.
      animated(key: const MediaKey.remote('playing'));
      final still = animated(profile: const AssetProfile());
      final paintable = still.paintable as FakeAssetPaintable;
      void paint() {
        final recorder = PictureRecorder();
        still.paint(Canvas(recorder), const Rect.fromLTWH(0, 0, 8, 8));
        recorder.endRecording().dispose();
      }

      ticks.tick(_ms(16));
      paint();
      ticks.tick(_ms(480));
      paint();

      expect(paintable.paints, hasLength(2));
      expect(
        paintable.paints.last.context.time,
        paintable.paints.first.context.time,
      );
    });

    test('a still surface and a playing one of the same entry say which '
        'they are when they paint', () {
      final playing = animated();
      final still = scope.attach(_key, _large, const AssetProfile());
      final paintable = playing.paintable as FakeAssetPaintable;
      void paint(AssetBinding binding) {
        final recorder = PictureRecorder();
        binding.paint(Canvas(recorder), const Rect.fromLTWH(0, 0, 8, 8));
        recorder.endRecording().dispose();
      }

      expect(still.paintable, same(paintable));
      paint(playing);
      paint(still);

      expect(
        [for (final paint in paintable.paints) paint.context.animate],
        [true, false],
      );
    });

    test('a small asset advances at 30 fps and a large one at 60', () {
      final small = animated(spec: _small, key: const MediaKey.remote('small'));
      final large = animated();
      var smallTicks = 0;
      var largeTicks = 0;
      small.addListener(() => smallTicks++);
      large.addListener(() => largeTicks++);

      for (var frame = 1; frame <= 12; frame++) {
        ticks.tick(Duration(microseconds: frame * 16667));
      }

      expect(largeTicks, 12);
      expect(smallTicks, 6);
    });
  });

  group('a surface that takes over from a loop', () {
    // Three frames of 40 ms, playing for a looping binding.
    (AssetBinding, FakeAssetPaintable) loop() {
      final binding = scope.attach(_key, _large, _plays);
      final paintable = producer.last.advance(
        AssetStage.full,
        tier: AssetTier.animated,
        frames: [_ms(40), _ms(40), _ms(40)],
      );
      return (binding, paintable);
    }

    void frame(AssetBinding binding, int ms) {
      ticks.tick(_ms(ms));
      final recorder = PictureRecorder();
      binding.paint(Canvas(recorder), const Rect.fromLTWH(0, 0, 10, 10));
      recorder.endRecording().dispose();
    }

    test('goes on from its frame, plays the pass out and ends at rest', () {
      final (looping, paintable) = loop();
      for (var ms = 0; ms <= 280; ms += 20) {
        frame(looping, ms);
      }
      // The third pass, 40 ms in.
      expect(paintable.frameShown, 1);

      final resting = scope.attach(
        _key,
        _large,
        const AssetProfile(animate: true, loop: false),
      );
      looping.detach();
      expect(paintable.rewinds + paintable.restarts, 0);
      frame(resting, 300);
      expect(paintable.frameShown, 1, reason: 'no step at the hand-over');
      expect(resting.playback, AssetPlayback.playing);

      frame(resting, 320);
      expect(paintable.frameShown, 2);
      frame(resting, 360);
      expect(paintable.frameShown, 0);
      ticks.tick(_ms(380));
      expect(resting.playback, AssetPlayback.ended);
      expect(ticks.isRunning, isFalse, reason: 'at rest it costs no ticks');
    });

    test('waits for a loop that is still painted', () {
      final (looping, paintable) = loop();
      final resting = scope.attach(
        _key,
        _large,
        const AssetProfile(animate: true, loop: false),
      );
      for (var ms = 0; ms <= 400; ms += 20) {
        frame(looping, ms);
      }
      expect(paintable.isHolding, isFalse);
      expect(resting.playback, AssetPlayback.playing);
    });
  });

  group('position and seek', () {
    test('read and move the playback of an entry, whoever binds it', () {
      final binding = scope.attach(_key, _large, _plays);
      final paintable = producer.last.advance(
        AssetStage.full,
        tier: AssetTier.animated,
        frames: [_ms(100), _ms(100), _ms(100)],
      );
      ticks.tick(_ms(0));
      binding.paint(Canvas(PictureRecorder()), const Rect.fromLTWH(0, 0, 8, 8));
      ticks.tick(_ms(150));
      binding.paint(Canvas(PictureRecorder()), const Rect.fromLTWH(0, 0, 8, 8));

      expect(scope.playbackPosition(_key, _large), _ms(150));

      scope.seekPlayback(_key, _large, _ms(250));
      expect(paintable.seeks, [_ms(250)]);
      expect(scope.playbackPosition(_key, _large), _ms(250));
    });

    test('an entry that does not exist or does not play has none', () {
      expect(scope.playbackPosition(_key, _large), isNull);
      scope.seekPlayback(_key, _large, _ms(250));

      scope.attach(_key, _large, _plays);
      producer.last.advance(AssetStage.full);
      expect(scope.playbackPosition(_key, _large), isNull);
    });
  });

  group('picture size', () {
    test('the content\'s proportion, from any entry of it that knows', () {
      expect(scope.pictureSizeOf(_key), isNull);
      scope.attach(_key, _small, _plays);
      producer.last.advance(AssetStage.placeholder);
      expect(scope.pictureSizeOf(_key), isNull);

      scope.attach(_key, _large, _plays);
      producer.last.advance(
        AssetStage.full,
        animated: true,
        pictureSize: const Size(512, 288),
      );

      expect(scope.pictureSizeOf(_key), const Size(512, 288));
    });
  });

  group('a held entry', () {
    test('holds every binding of the entry, those that attach later too, '
        'and nothing else; released, they go on from their frame', () {
      final a = animated();
      final paintable = a.paintable as FakeAssetPaintable;
      final other = animated(key: const MediaKey.remote('anim-2'));
      final resumes = paintable.resumes;

      final hold = scope.holdPlayback(_key, _large);
      final b = scope.attach(_key, _large, _plays);

      expect(a.isPlaying, isFalse);
      expect(b.isPlaying, isFalse);
      expect(a.visible, isTrue);
      expect(paintable.keepsFrame, isTrue);
      expect(other.isPlaying, isTrue);

      hold
        ..release()
        ..release();

      expect(a.isPlaying, isTrue);
      expect(b.isPlaying, isTrue);
      expect(paintable.keepsFrame, isFalse);
      expect(paintable.resumes, resumes + 1);
    });

    test('every surface draws the picture of the first hold until the last '
        "is released; a later hold's picture is disposed", () {
      final a = animated();
      final paintable = a.paintable as FakeAssetPaintable;
      Image picture() {
        final recorder = PictureRecorder();
        Canvas(recorder).drawRect(
          const Rect.fromLTWH(0, 0, 2, 2),
          Paint()..color = const Color(0xFF0000FF),
        );
        final drawn = recorder.endRecording();
        final image = drawn.toImageSync(2, 2);
        drawn.dispose();
        return image;
      }

      final first = picture();
      final second = picture();
      addTearDown(first.dispose);
      final hold = scope.holdPlayback(_key, _large, picture: first);
      final again = scope.holdPlayback(_key, _large, picture: second);

      expect(paintable.heldPictures, [first]);
      expect(second.debugDisposed, isTrue);

      again.release();
      expect(paintable.heldPicture, first);
      hold.release();
      expect(paintable.heldPictures, [first, null]);
    });

    test('a picture held for no entry is disposed', () {
      final recorder = PictureRecorder();
      Canvas(recorder).drawPaint(Paint());
      final drawn = recorder.endRecording();
      final image = drawn.toImageSync(1, 1);
      drawn.dispose();

      scope.holdPlayback(_key, _large, picture: image);
      expect(image.debugDisposed, isTrue);
    });

    test('an entry that does not exist has nothing to hold', () {
      final hold = scope.holdPlayback(_key, _large);

      expect(hold.isReleased, isTrue);
      expect(scope.contains(_key, _large), isFalse);
    });
  });

  group('global pause layers', () {
    test('any layer stops playback and clearing it resumes', () {
      final binding = animated();

      scope.clock.setPaused(PlaybackPauseLayer.routeMoving, paused: true);
      expect(binding.isPlaying, isFalse);
      expect(ticks.isRunning, isFalse);

      scope.clock.setPaused(PlaybackPauseLayer.routeMoving, paused: false);
      expect(binding.isPlaying, isTrue);
      expect(ticks.isRunning, isTrue);
    });

    test('layers are independent: playback needs all of them clear', () {
      final binding = animated();
      scope.clock
        ..setPaused(PlaybackPauseLayer.fastScroll, paused: true)
        ..setPaused(PlaybackPauseLayer.lowPower, paused: true)
        ..setPaused(PlaybackPauseLayer.fastScroll, paused: false);

      expect(binding.isPlaying, isFalse);

      scope.clock.setPaused(PlaybackPauseLayer.lowPower, paused: false);
      expect(binding.isPlaying, isTrue);
    });

    test('a window that loses focus holds a binding and its first frame back '
        'carries that frame\'s time, a single step after ten seconds', () {
      final lifecycle = ManualPlaybackLifecycleSource(
        initial: AppLifecycleState.resumed,
      );
      addTearDown(lifecycle.dispose);
      final activity = PlaybackActivity(
        clock: scope.clock,
        lifecycle: lifecycle,
        policy: const PlaybackActivityPolicy(pausesOnFocusLoss: true),
      );
      addTearDown(activity.dispose);
      final binding = animated();
      final paintable = binding.paintable as FakeAssetPaintable;
      var signals = 0;
      binding.addListener(() => signals++);
      ticks.tick(_ms(16));

      lifecycle.emit(AppLifecycleState.inactive);
      expect(binding.isPlaying, isFalse);
      expect(ticks.isRunning, isFalse);
      lifecycle.emit(AppLifecycleState.resumed);
      expect(binding.isPlaying, isTrue);
      ticks.tick(_ms(10016));
      final recorder = PictureRecorder();
      binding.paint(Canvas(recorder), const Rect.fromLTWH(0, 0, 8, 8));
      recorder.endRecording().dispose();

      expect(signals, 2, reason: 'one tick before the pause, one after');
      // The pause does not count: one display frame after the last.
      expect(
        paintable.paints.single.context.time,
        _ms(16) + const Duration(microseconds: 16667),
      );
      expect(scope.isAttached(_key, _large), isTrue);
    });

    test('pausing does not detach or unpin anything', () {
      animated();

      scope.clock.setPaused(PlaybackPauseLayer.surfaceHidden, paused: true);

      expect(scope.isAttached(_key, _large), isTrue);
    });
  });

  group('one pass, a rest frame and a replay', () {
    final frames = [_ms(40), _ms(60), _ms(80)]; // a pass of 180 ms
    const once = AssetProfile(animate: true, loop: false);

    AssetBinding playing({AssetProfile profile = once, MediaKey key = _key}) {
      final binding = scope.attach(key, _large, profile);
      producer.last.advance(
        AssetStage.full,
        tier: AssetTier.animated,
        frames: frames,
      );
      return binding;
    }

    void paint(AssetBinding binding) {
      final recorder = PictureRecorder();
      binding.paint(Canvas(recorder), const Rect.fromLTWH(0, 0, 8, 8));
      recorder.endRecording().dispose();
    }

    // The engine's frame at [ms]: the clock ticks, the surface repaints.
    void frame(AssetBinding binding, int ms) {
      ticks.tick(_ms(ms));
      paint(binding);
    }

    // Plays a whole pass; the binding hears it has ended one frame later.
    void playPass(AssetBinding binding, {int from = 1000}) {
      frame(binding, from);
      frame(binding, from + 40);
      frame(binding, from + 100);
      frame(binding, from + 180);
      ticks.tick(_ms(from + 196));
    }

    test(
      'a binding that plays is playing, and idle while nothing animates',
      () {
        expect(playing().playback, AssetPlayback.playing);
        expect(
          animated(
            profile: const AssetProfile(),
            key: const MediaKey.remote('b'),
          ).playback,
          AssetPlayback.idle,
        );
      },
    );

    test('the pass ends: the binding says so, signals once more and stops '
        'costing ticks', () {
      final binding = playing();
      var heard = 0;
      binding.addListener(() => heard++);
      frame(binding, 1000);
      frame(binding, 1040);
      frame(binding, 1100);
      expect(binding.playback, AssetPlayback.playing);

      frame(binding, 1180);
      expect(
        binding.playback,
        AssetPlayback.playing,
        reason: 'the paint held the frame; the next tick hears it',
      );
      heard = 0;
      ticks.tick(_ms(1196));

      expect(binding.playback, AssetPlayback.ended);
      expect(heard, greaterThan(0));
      expect(ticks.isRunning, isFalse);
      expect(binding.isPlaying, isFalse);
    });

    test('a profile that loops never ends', () {
      final binding = playing(profile: const AssetProfile(animate: true));

      playPass(binding);
      playPass(binding, from: 2000);

      expect(binding.playback, AssetPlayback.playing);
      expect(ticks.isRunning, isTrue);
    });

    test('it paints with the profile\'s loop and rest frame', () {
      final binding = playing(
        profile: const AssetProfile(
          animate: true,
          loop: false,
          restFrame: AssetRestFrame.last,
        ),
      );
      final paintable = binding.paintable as FakeAssetPaintable;

      frame(binding, 1000);

      final context = paintable.paints.single.context;
      expect(context.loop, isFalse);
      expect(context.restFrame, AssetRestFrame.last);
    });

    test('it paints and advances with the profile\'s half frame rate', () {
      final binding = playing(
        profile: const AssetProfile(animate: true, halfFrameRate: true),
      );
      final paintable = binding.paintable as FakeAssetPaintable;

      frame(binding, 1000);
      binding.advancePlayback();

      expect(paintable.paints.single.context.halfFrameRate, isTrue);
      expect(paintable.advances.last.halfFrameRate, isTrue);
    });

    test('a profile plays every frame unless it asks for half', () {
      final binding = playing(profile: const AssetProfile(animate: true));
      final paintable = binding.paintable as FakeAssetPaintable;

      frame(binding, 1000);

      expect(paintable.paints.single.context.halfFrameRate, isFalse);
    });

    test('replay refuses while a pass runs, then plays another once it '
        'ended', () {
      final binding = playing();
      final paintable = binding.paintable as FakeAssetPaintable;
      frame(binding, 1000);
      frame(binding, 1040);

      expect(binding.replay(), isFalse);
      expect(paintable.restarts, 0);

      frame(binding, 1100);
      frame(binding, 1180);
      ticks.tick(_ms(1196));
      expect(binding.playback, AssetPlayback.ended);

      expect(binding.replay(), isTrue);
      expect(paintable.restarts, 1);
      expect(binding.playback, AssetPlayback.playing);
      expect(ticks.isRunning, isTrue);
      expect(binding.replay(), isFalse, reason: 'it is running again');

      // The new pass counts from its first paint and ends like the first.
      playPass(binding, from: 3000);
      expect(binding.playback, AssetPlayback.ended);
    });

    test('a replay signals the surface so it repaints', () {
      final binding = playing();
      playPass(binding);
      var heard = 0;
      binding.addListener(() => heard++);

      binding.replay();

      expect(heard, 1);
    });

    test('a profile that does not animate holds its first frame until a '
        'replay plays it', () {
      final binding = animated(
        profile: const AssetProfile(loop: false),
        key: const MediaKey.remote('held'),
      );
      expect(binding.playback, AssetPlayback.idle);
      expect(ticks.isRunning, isFalse);

      expect(binding.replay(), isTrue);

      expect(binding.playback, AssetPlayback.playing);
      expect(ticks.isRunning, isTrue);
      expect(binding.replay(), isFalse);
    });

    test('a replay paints at the clock again, not at the time it held', () {
      final binding = animated(
        profile: const AssetProfile(loop: false),
        key: const MediaKey.remote('held'),
      );
      final paintable = binding.paintable as FakeAssetPaintable;
      paint(binding);
      expect(paintable.paints.single.context.animate, isFalse);

      binding.replay();
      ticks.tick(_ms(500));
      paint(binding);

      expect(paintable.paints.last.context.animate, isTrue);
      expect(paintable.paints.last.context.time, _ms(500));
    });

    test('replay refuses a binding that is hidden, detached, still or '
        'short of the animated stage', () {
      final hidden = playing()..visible = false;
      expect(hidden.replay(), isFalse);

      final still = scope.attach(
        const MediaKey.remote('still'),
        _large,
        const AssetProfile(loop: false),
      );
      producer.last.advance(AssetStage.full);
      expect(still.replay(), isFalse);

      final early = scope.attach(
        const MediaKey.remote('early'),
        _large,
        const AssetProfile(loop: false),
      );
      producer.last.advance(AssetStage.placeholder);
      expect(early.replay(), isFalse);

      final gone = playing(key: const MediaKey.remote('gone'))..detach();
      expect(gone.replay(), isFalse);
    });

    test('a paused clock holds the pass where it is, and the pass ends '
        'after it resumes', () {
      final binding = playing();
      frame(binding, 1000);
      scope.clock.setPaused(PlaybackPauseLayer.lowPower, paused: true);
      expect(ticks.isRunning, isFalse);
      expect(binding.playback, AssetPlayback.playing);

      scope.clock.setPaused(PlaybackPauseLayer.lowPower, paused: false);
      // The pause does not count, so the pass goes on from where it was and
      // ends a whole pass of playback time later, not at once.
      frame(binding, 5000);
      expect(binding.playback, AssetPlayback.playing);
      for (var ms = 5040; ms <= 5400; ms += 40) {
        frame(binding, ms);
      }
      ticks.tick(_ms(5416));

      expect(binding.playback, AssetPlayback.ended);
    });

    test('a binding that starts playing wakes a playback another binding '
        'left holding', () {
      final first = playing();
      playPass(first);
      expect(first.playback, AssetPlayback.ended);
      final paintable = first.paintable as FakeAssetPaintable;

      final second = scope.attach(_key, _large, once);

      expect(second.playback, AssetPlayback.playing);
      expect(paintable.restarts, 1);
    });
  });
}
