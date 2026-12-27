import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

const _spec = AssetSpec(pixelWidth: 64, pixelHeight: 64);
const _profile = AssetProfile();

MediaKey _id(int n) => MediaKey.remote('doc-$n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeAssetProducer producer;
  late ManualMemoryPressure pressure;
  late AssetCacheScope scope;
  late RecordingDiagnostics diagnostics;

  setUp(() {
    diagnostics = RecordingDiagnostics.install();
    producer = FakeAssetProducer();
    pressure = ManualMemoryPressure();
    scope = AssetCacheScope(
      producer: producer,
      budgets: const AssetCacheBudgets(stillBytes: 250, animatedBytes: 300),
      memoryPressure: pressure,
      clock: PlaybackClock(ticks: ManualPlaybackTickSource()),
    );
  });
  tearDown(() {
    scope.dispose();
    pressure.dispose();
  });

  // Attaches content [n], makes it full at [bytes] unless the cache still
  // has it, and detaches it.
  void show(int n, {int bytes = 100}) {
    final binding = scope.attach(_id(n), _spec, _profile);
    if (!binding.readiness.isFinal) {
      producer.last.advance(AssetStage.full, bytes: bytes);
    }
    binding.detach();
  }

  test('a scope reports its budgets per tier when made and when set', () {
    expect(diagnostics.whereOp(AssetCacheOp.budgets), [
      isMpxEvent(
        level: MpxEventLevel.info,
        category: 'assets',
        fields: {'stillBudget': 250, 'animatedBudget': 300},
      ),
    ]);

    scope.budgets = const AssetCacheBudgets(
      stillBytes: 500,
      animatedBytes: 600,
    );

    expect(
      diagnostics.whereOp(AssetCacheOp.budgets).last,
      isMpxEvent(fields: {'stillBudget': 500, 'animatedBudget': 600}),
    );
  });

  test('a download that fails is a warning, a decode that fails is not', () {
    scope.attach(_id(1), _spec, _profile);
    producer.last
      ..waiting()
      ..fail(
        const FetchFailure.permanent('refused'),
        kind: AssetFailureKind.permanent,
      );
    scope.attach(_id(2), _spec, _profile);
    producer.last.fail(const FormatException('broken'));

    expect(diagnostics.whereOp(BindingOp.attemptFailed), [
      isMpxEvent(
        level: MpxEventLevel.warning,
        category: 'binding',
        fields: {'failure': 'permanent', 'downloading': true},
      ),
      isMpxEvent(
        level: MpxEventLevel.info,
        category: 'binding',
        fields: {'failure': 'transient', 'downloading': false},
      ),
    ]);
  });

  test('budgets set after dispose are only remembered', () {
    final disposed = AssetCacheScope(
      producer: producer,
      clock: PlaybackClock(ticks: ManualPlaybackTickSource()),
    )..dispose();
    diagnostics.clear();

    disposed.budgets = const AssetCacheBudgets(stillBytes: 1, animatedBytes: 1);

    expect(disposed.budgets.stillBytes, 1);
    expect(diagnostics.whereOp(AssetCacheOp.budgets), isEmpty);
  });

  test('an entry the budget drops is reported as evicted, with its tier, '
      'its bytes and the tier after it', () {
    show(1);
    show(2);
    show(3);

    expect(diagnostics.whereOp(AssetCacheOp.evicted), [
      isMpxEvent(
        level: MpxEventLevel.debug,
        mediaKey: _id(1),
        fields: {
          'tier': 'still',
          'bytes': 100,
          'reason': 'budget',
          'tierBytes': 200,
          'budget': 250,
        },
      ),
    ]);
    expect(scope.usage.of(AssetTier.still).evictions, 1);
  });

  test('the memory-pressure signal reports each entry it drops', () {
    show(1);
    show(2);
    pressure.raise();

    expect(
      diagnostics.whereOp(AssetCacheOp.evicted).map((e) => e.fields['reason']),
      ['pressure', 'pressure'],
    );
  });

  test('content decoded again after an eviction is a re-decode', () {
    show(1);
    show(2);
    show(3); // evicts 1
    diagnostics.clear();

    show(1);

    expect(diagnostics.whereOp(AssetCacheOp.redecoded), [
      isMpxEvent(
        level: MpxEventLevel.debug,
        mediaKey: _id(1),
        fields: {'tier': 'still', 'pixelWidth': 64, 'pixelHeight': 64},
      ),
    ]);
    expect(scope.usage.of(AssetTier.still).redecodes, 1);
  });

  test('content kept by the budget is not decoded again', () {
    show(1);
    show(2);
    show(1);
    show(2);

    expect(producer.attempts, hasLength(2));
    expect(diagnostics.whereOp(AssetCacheOp.redecoded), isEmpty);
    expect(scope.usage.of(AssetTier.still).redecodes, 0);
  });

  test('usage gives each tier its budget, its bytes and what is pinned', () {
    show(1);
    final binding = scope.attach(_id(2), _spec, _profile);
    producer.last.advance(AssetStage.full, bytes: 120);

    final still = scope.usage.of(AssetTier.still);
    expect(still.budget, 250);
    expect(still.bytes, 220);
    expect(still.unpinnedBytes, 100);
    expect(still.pinnedBytes, 120);
    expect(still.entries, 2);
    expect(scope.usage.of(AssetTier.animated).bytes, 0);

    binding.detach();
  });
}
