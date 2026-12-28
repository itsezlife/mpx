import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/src/render/motion/loop_budget.dart';

/// Writes loops of [bytes] at 512, which go with the area; gives the side each
/// got and how often each was begun.
(Map<String, int>, Map<String, int>) _write(int limit, Map<String, int> bytes) {
  final budget = LoopBudget<String>(limit, {
    for (final name in bytes.keys) name: 512,
  });
  final sides = <String, int>{};
  final begun = <String, int>{};
  var used = 0;
  while (true) {
    final turn = budget.next;
    if (turn == null) break;
    if (turn.side == 0) {
      sides[turn.loop] = 0;
      break;
    }
    begun.update(turn.loop, (times) => times + 1, ifAbsent: () => 1);
    final size = bytes[turn.loop]! * turn.side * turn.side ~/ (512 * 512);
    if (size > turn.allowed) {
      budget.tooLarge(turn, size);
      continue;
    }
    budget.written(turn, size);
    sides[turn.loop] = turn.side;
    used += size;
  }
  expect(used, lessThanOrEqualTo(limit));
  return (sides, begun);
}

void main() {
  test('what fits is written once, as it is', () {
    final (sides, begun) = _write(100, {'a': 12, 'b': 9, 'c': 8});
    expect(sides, {'a': 512, 'b': 512, 'c': 512});
    expect(begun, {'a': 1, 'b': 1, 'c': 1});
  });

  test('a heavy one waits for the light ones and takes what they leave', () {
    final (sides, begun) = _write(100, {'heavy': 67, 'a': 10, 'b': 10});
    expect(sides, {'a': 512, 'b': 512, 'heavy': 512});
    expect(begun['heavy'], 2);
  });

  test('only the heavy one is made smaller, and no more than it must', () {
    final (sides, _) = _write(1000, {'heavy': 2000, 'a': 100});
    expect(sides['a'], 512);
    // The root of 900 of 2000, and a little less.
    expect(sides['heavy'], inInclusiveRange(320, 343));
  });

  test('heavy ones share alike', () {
    final (sides, _) = _write(1000, {'a': 2000, 'b': 2000});
    expect(sides['a']! - sides['b']!, inInclusiveRange(-60, 60));
    expect(sides['a'], greaterThan(200));
  });

  test('below a size worth sending there is none', () {
    final (sides, _) = _write(10, {'a': 2000});
    expect(sides['a'], 0);
  });
}
