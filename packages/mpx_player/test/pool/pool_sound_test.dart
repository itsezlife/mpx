import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

/// How the pool files its players' sound and does what the verdicts say.
void main() {
  const a = MediaKey.remote('a');
  const b = MediaKey.remote('b');

  late FakePlayerBackend backend;
  late FakeSoundArbiter arbiter;
  late PlayerPool pool;
  late List<(MediaKey, SoundRefusal)> refused;

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  setUp(() {
    backend = FakePlayerBackend();
    arbiter = FakeSoundArbiter();
    refused = [];
    pool = PlayerPool(
      backend: backend,
      arbiter: arbiter,
      budget: const PlayerBudget(active: 2, prepared: 1),
      onSoundRefused: (key, reason) => refused.add((key, reason)),
    );
  });
  tearDown(() => pool.dispose());

  /// The next claim gets its verdict from the test.
  FakeSoundHandle hold() => arbiter.file(const SoundClaim(SoundKind.music));

  FakePlayerEngine engine(MediaKey key) => backend.latestFor(key)!;

  test('an audible player files a claim for a video, a silent one '
      'none', () async {
    pool.lease(b)
      ..setVolume(0)
      ..play();
    pool.lease(a).play();
    await settle();
    expect(
      [for (final h in arbiter.handles) h.claim],
      const [SoundClaim(SoundKind.videoSound)],
    );
  });

  test('a play the platform refuses is a refused claim, and the next play a '
      'new one', () async {
    backend.refusesNextPlay = true;
    final lease = pool.lease(a)..play();
    await settle();
    await settle();

    expect(refused, [(a, SoundRefusal.activationFailed)]);
    expect(lease.state.value.playing, isFalse);
    expect(lease.state.value.isRefused, isTrue);
    expect(arbiter.holders, isEmpty);

    lease.play();
    await settle();
    expect(refused, hasLength(1));
    expect(lease.state.value.playing, isTrue);
    expect(lease.state.value.isRefused, isFalse);
    expect(arbiter.holders, hasLength(1));
  });

  test('without an arbiter it has the one of its backend', () async {
    final other = PlayerPool(backend: backend);
    addTearDown(other.dispose);
    other.lease(a).play();
    await settle();
    expect(backend.arbiter.holders, const [SoundClaim(SoundKind.videoSound)]);
    expect(arbiter.handles, isEmpty);
  });

  group('while the claim waits', () {
    test('the player is asked to play and does not sound yet', () async {
      final music = hold();
      final lease = pool.lease(a)..play();
      await settle();
      expect(arbiter.last.verdict, const SoundVerdict.wait());
      expect(lease.state.value.playing, isTrue);
      expect(engine(a).state.value.playing, isFalse);

      music.answer(SoundAnswer.done);
      expect(engine(a).state.value.playing, isTrue);
      expect(lease.state.value.playing, isTrue);
    });

    test('a pause gives it up', () async {
      final music = hold();
      final lease = pool.lease(a)..play();
      await settle();
      lease.pause();
      expect(arbiter.last.isOver, isTrue);
      music.answer(SoundAnswer.done);
      expect(engine(a).state.value.playing, isFalse);
      expect(lease.state.value.playing, isFalse);
    });

    test('a player that ended starts over once it may', () async {
      final lease = pool.lease(a)..play();
      await settle();
      engine(a).advance(const Duration(minutes: 2));
      expect(pool.soundOwner, isNull);
      final music = hold();
      lease.play();
      await settle();
      expect(pool.soundOwner, a);
      expect(engine(a).state.value.phase, PlayerPhase.ended);
      music.answer(SoundAnswer.done);
      expect(engine(a).state.value.phase, PlayerPhase.ready);
      expect(engine(a).state.value.playing, isTrue);
    });

    test('one that plays muted stays silent and plays on', () async {
      final lease = pool.lease(a)
        ..setVolume(0)
        ..play();
      await settle();
      final music = hold();
      lease.setVolume(0.5);
      expect(engine(a).state.value.playing, isTrue);
      expect(engine(a).state.value.volume, 0);
      expect(lease.state.value.volume, 0.5);

      music.answer(SoundAnswer.done);
      expect(engine(a).state.value.volume, 0.5);
    });
  });

  test('a refusal pauses it and is told to the host', () async {
    arbiter.refuseNext = SoundRefusal.callInProgress;
    final lease = pool.lease(a)..play();
    await settle();
    expect(lease.state.value.playing, isFalse);
    expect(engine(a).state.value.playing, isFalse);
    expect(pool.soundOwner, isNull);
    expect(refused, [(a, SoundRefusal.callInProgress)]);
  });

  test('a stop pauses it for good', () async {
    final lease = pool.lease(a)..play();
    await settle();
    arbiter.last.give(const SoundVerdict.stop());
    expect(lease.state.value.playing, isFalse);
    expect(arbiter.last.isOver, isTrue);
    expect(arbiter.holding, isEmpty);
  });

  test('a duck turns the engine down, not what the host set', () async {
    final lease = pool.lease(a)
      ..setVolume(0.5)
      ..play();
    await settle();
    arbiter.last.give(const SoundVerdict.goOnAtLevel(0.2));
    expect(engine(a).state.value.volume, closeTo(0.1, 1e-9));
    expect(lease.state.value.volume, 0.5);
    lease.setVolume(1);
    expect(engine(a).state.value.volume, closeTo(0.2, 1e-9));
    arbiter.last.give(const SoundVerdict.goOn());
    expect(engine(a).state.value.volume, 1);
  });

  group('paused for a while', () {
    late PlayerLease lease;
    late FakeSoundHandle claim;

    setUp(() async {
      lease = pool.lease(a)..play();
      await settle();
      claim = arbiter.last
        ..give(const SoundVerdict.pause(after: SoundAfter.comesBackPlaying));
    });

    test('it answers, keeps its claim and comes back', () {
      expect(lease.state.value.playing, isFalse);
      expect(claim.answers, [SoundAnswer.done]);
      expect(pool.soundOwner, a);
      claim.give(const SoundVerdict.goOn());
      expect(lease.state.value.playing, isTrue);
      expect(engine(a).state.value.playing, isTrue);
    });

    test('its user plays it: it files anew', () async {
      lease.play();
      await settle();
      expect(claim.isOver, isTrue);
      expect(arbiter.last, isNot(same(claim)));
      expect(engine(a).state.value.playing, isTrue);
    });

    test('given back paused, it gives the sound up', () {
      claim.give(const SoundVerdict.goOn(playing: false));
      expect(lease.state.value.playing, isFalse);
      expect(claim.isOver, isTrue);
      expect(pool.soundOwner, isNull);
    });

    test('its last lease goes: nothing comes back', () {
      lease.release();
      expect(claim.isOver, isTrue);
      expect(engine(a).state.value.playing, isFalse);
    });
  });

  group('paused by the platform ahead of its verdict', () {
    test('the claim names the output of its engine', () async {
      pool.lease(a).play();
      await settle();
      expect(arbiter.last.outputId, engine(a).soundOutput);
      expect(arbiter.last.outputId, isNotNull);
    });

    test('and the output of the engine that follows it', () async {
      pool.lease(a).play();
      await settle();
      final first = engine(a).soundOutput;
      // Wishing for effects has the next prepare make another engine.
      pool.lease(a, effects: true).play();
      await settle();
      expect(engine(a).soundOutput, isNot(first));
      expect(arbiter.last.outputId, engine(a).soundOutput);
    });

    test('is not its user pausing: told to go on, it plays again', () async {
      final hands = FakeSoundHands();
      final policy = SoundPolicies.videoOnly(SoundPlatform.android);
      final real = PolicySoundArbiter(policy: policy, hands: hands);
      final other = PlayerPool(backend: backend, arbiter: real);
      addTearDown(() async {
        other.dispose();
        await real.dispose();
      });
      final lease = other.lease(a)..play();
      await settle();
      final output = engine(a).soundOutput!;
      expect(hands.armed[SoundSystemEvent.outputGone], {output});

      engine(a).pauseAhead();
      expect(engine(a).isPausedAhead, isTrue);
      expect(lease.state.value.playing, isTrue);
      expect(other.soundOwner, a);
      // An event whose cell lets it go on after all.
      hands.report(
        SoundSignal.began(SoundSystemEvent.anotherApp, paused: {output}),
      );
      expect(engine(a).isPausedAhead, isFalse);
      expect(lease.state.value.playing, isTrue);
    });
  });
}
