import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

void main() {
  const a = MediaKey.remote('a');
  const b = MediaKey.remote('b');
  final warm = AdjustPart(values: const {AdjustTool.warmth: 0.5});
  final dark = AdjustPart(values: const {AdjustTool.exposure: -0.5});

  late FakePlayerBackend backend;
  late PlayerPool pool;

  void open({
    AdjustSupport effects = AdjustSupport.perPixel,
    PlayerBudget budget = const PlayerBudget(),
  }) {
    backend = FakePlayerBackend(effects: effects);
    pool = PlayerPool(backend: backend, budget: budget);
    addTearDown(pool.dispose);
  }

  setUp(open);

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  VideoEffectChainContract.run(() async {
    open();
    final lease = pool.lease(a, effects: true)..prepare();
    await settle();
    return VideoEffectChainHarness(
      chain: lease.effects!,
      release: lease.release,
    );
  });

  test('a player nobody wished a chain for has none', () async {
    final lease = pool.lease(a)..play();
    await settle();

    expect(lease.effects, isNull);
    expect(backend.created.single.hasEffects, isFalse);
  });

  test(
    'a backend without chains gives none and is not asked for one',
    () async {
      open(effects: AdjustSupport.none);
      final lease = pool.lease(a, effects: true)..prepare();
      await settle();

      expect(lease.effects, isNull);
      expect(backend.created.single.hasEffects, isFalse);
    },
  );

  test('values set before there is an engine are in its first frame', () {
    final lease = pool.lease(a, effects: true);
    lease.effects!.setAdjust(warm);
    expect(backend.created, isEmpty);

    lease.prepare();

    expect(backend.created.single.adjust, warm);
  });

  test('values change on the engine that plays', () async {
    final lease = pool.lease(a, effects: true)..play();
    await settle();

    lease.effects!.setAdjust(warm);
    expect(backend.created.single.adjust, warm);
    lease.effects!.setAdjust(null);
    expect(backend.created.single.adjust, isNull);
  });

  test('a player that plays without a chain starts anew with one, once, from '
      'where it is and as it was set', () async {
    final viewer = pool.lease(a)
      ..setVolume(0.4)
      ..setLooping(looping: true)
      ..play()
      ..attachView();
    await settle();
    backend.latestFor(a)!.advance(const Duration(seconds: 7));

    final editor = pool.lease(a, effects: true);
    expect(backend.created, hasLength(1), reason: 'not before it is prepared');
    editor.prepare();
    await settle();
    editor
      ..prepare()
      ..play();

    expect(backend.created, hasLength(2));
    expect(backend.live.single.hasEffects, isTrue);
    expect(backend.live.single.preparedFrom, const Duration(seconds: 7));
    final PlayerState(:playing, :volume, :looping) = viewer.state.value;
    expect((playing, volume, looping), (true, 0.4, true));
    expect(pool.soundOwner, a);
  });

  test('an engine made anew after the budget took the last keeps the '
      'values', () async {
    open(budget: const PlayerBudget(prepared: 0));
    final editor = pool.lease(a, effects: true)..prepare();
    editor.effects!.setAdjust(warm);
    await settle();
    editor.seekTo(const Duration(seconds: 3));
    pool.lease(b).play();
    await settle();
    expect(backend.latestFor(a)!.isDisposed, isTrue);

    editor.effects!.setAdjust(dark);
    editor.prepare();

    final engine = backend.latestFor(a)!;
    expect(engine.isDisposed, isFalse);
    expect(engine.hasEffects, isTrue);
    expect(engine.adjust, dark);
    expect(engine.preparedFrom, const Duration(seconds: 3));
  });

  test('an engine made anew after a failure keeps the values', () async {
    final editor = pool.lease(a, effects: true)..prepare();
    editor.effects!.setAdjust(warm);
    await settle();
    backend.latestFor(a)!.fail('gone');

    editor.prepare();

    expect(backend.created, hasLength(2));
    expect(backend.live.map((engine) => engine.adjust), contains(warm));
  });

  test('released, its values are gone from a player others show, which goes '
      'on', () async {
    final viewer = pool.lease(a)..attachView();
    final editor = pool.lease(a, effects: true)..play();
    editor.effects!.setAdjust(warm);
    await settle();

    editor.release();

    expect(backend.live.single.adjust, isNull);
    viewer.play();
    expect(backend.created, hasLength(1), reason: 'an idle chain, no restart');
  });

  test('left with a chain nobody wishes for, a player off screen is made '
      'plain when it is prepared, from where it was', () async {
    final editor = pool.lease(a, effects: true)..play();
    await settle();
    backend.latestFor(a)!.advance(const Duration(seconds: 4));
    editor.release();
    expect(backend.live, hasLength(1), reason: 'warm');

    pool.lease(a).prepare();

    expect(backend.live.single.hasEffects, isFalse);
    expect(backend.live.single.preparedFrom, const Duration(seconds: 4));
  });

  test('of two leases with a chain the newer one is drawn', () async {
    final first = pool.lease(a, effects: true)..prepare();
    final second = pool.lease(a, effects: true)..prepare();
    first.effects!.setAdjust(warm);
    expect(backend.created.single.adjust, isNull);
    second.effects!.setAdjust(dark);
    expect(backend.created.single.adjust, dark);

    second.release();

    expect(backend.created, hasLength(1));
    expect(backend.created.single.adjust, warm);
  });

  test('a chain is silent once the pool is gone', () {
    final chain = pool.lease(a, effects: true).effects!;
    pool.dispose();

    chain.setAdjust(warm);

    expect(chain.adjust.value, isNull);
  });
}
