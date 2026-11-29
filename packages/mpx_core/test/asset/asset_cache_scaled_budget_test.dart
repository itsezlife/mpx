import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

const _mib = 1024 * 1024;

void main() {
  group('AssetBudgetScale', () {
    const scale = AssetBudgetScale(
      fraction: 0.25,
      floorBytes: 24 * _mib,
      ceilingBytes: 128 * _mib,
    );

    test('takes its fraction of the memory between its floor and ceiling', () {
      expect(scale.of(256 * _mib), 64 * _mib);
      expect(scale.of(384 * _mib), 96 * _mib);
    });

    test('never goes below the floor or above the ceiling', () {
      expect(scale.of(32 * _mib), 24 * _mib);
      expect(scale.of(4096 * _mib), 128 * _mib);
    });
  });

  group('AssetCacheBudgets.scaled', () {
    const still = AssetBudgetScale(
      fraction: 0.25,
      floorBytes: 24 * _mib,
      ceilingBytes: 128 * _mib,
    );
    const animated = AssetBudgetScale(
      fraction: 0.125,
      floorBytes: 32 * _mib,
      ceilingBytes: 64 * _mib,
    );

    test('scales each tier by its own scale', () {
      final budgets = AssetCacheBudgets.scaled(
        memoryBytes: 512 * _mib,
        still: still,
        animated: animated,
      );

      expect(budgets.stillBytes, 128 * _mib);
      expect(budgets.animatedBytes, 64 * _mib);
    });

    test('a device that reads no memory gets the fallback', () {
      const fallback = AssetCacheBudgets(
        stillBytes: 48 * _mib,
        animatedBytes: 32 * _mib,
      );
      final budgets = AssetCacheBudgets.scaled(
        memoryBytes: null,
        still: still,
        animated: animated,
        fallback: fallback,
      );

      expect(budgets, fallback);
    });

    test('without a fallback an unread device keeps the defaults', () {
      expect(
        AssetCacheBudgets.scaled(
          memoryBytes: null,
          still: still,
          animated: animated,
        ),
        AssetCacheBudgets.defaults,
      );
    });

    test('a device short of memory is held to the floors', () {
      final budgets = AssetCacheBudgets.scaled(
        memoryBytes: 512 * _mib,
        still: still,
        animated: animated,
        lowMemory: true,
      );

      expect(budgets.stillBytes, 24 * _mib);
      expect(budgets.animatedBytes, 32 * _mib);
    });
  });
}
