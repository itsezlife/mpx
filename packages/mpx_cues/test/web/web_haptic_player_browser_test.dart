@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues/testing.dart';

/// What the page's `navigator` is asked, in place of its own calls.
final class _Navigator {
  _Navigator() {
    _put('vibrate', _vibrate.toJS);
    touched(wasTouched: true);
  }

  static const List<String> _names = ['vibrate', 'userActivation'];

  final JSObject _navigator = globalContext['navigator']! as JSObject;
  final List<List<int>> asked = [];

  bool _vibrate(JSArray<JSNumber> pattern) {
    asked.add([for (final length in pattern.toDart) length.toDartInt]);
    return true;
  }

  // An own property stands in front of the browser's, which stays below it.
  void _put(String name, JSAny? value) {
    final property = JSObject()
      ..['value'] = value
      ..['configurable'] = true.toJS;
    (globalContext['Object']! as JSObject).callMethod<JSAny?>(
      'defineProperty'.toJS,
      _navigator,
      name.toJS,
      property,
    );
  }

  void touched({required bool wasTouched}) =>
      _put('userActivation', JSObject()..['hasBeenActive'] = wasTouched.toJS);

  void cannotVibrate() => _put('vibrate', null);

  void restore() {
    for (final name in _names) {
      _navigator.delete(name.toJS);
    }
  }
}

void main() {
  late _Navigator navigator;

  setUp(() => navigator = _Navigator());
  tearDown(() => navigator.restore());

  WebHapticPlayer? opened() {
    final player = WebHapticPlayer.open();
    expect(player, isNotNull);
    return player;
  }

  HapticPlayerContract.run(PlatformHapticPlayer.forPlatform);

  const notice = HapticPattern([
    HapticSegment.on(Duration(milliseconds: 200)),
    HapticSegment.off(Duration(milliseconds: 100)),
    HapticSegment.on(Duration(milliseconds: 200)),
  ], nearest: HapticKind.notification);

  test('a pattern is what the browser is asked for', () {
    final player = PlatformHapticPlayer.forPlatform();
    expect(player.patternSupport, HapticPatternSupport.timed);
    player.playPattern(notice);
    expect(navigator.asked, [
      [200, 100, 200],
    ]);
  });

  test('strengths are one, and a wait at the start comes after no pulse', () {
    opened()!.playPattern(
      const HapticPattern([
        HapticSegment.off(Duration(milliseconds: 30)),
        HapticSegment.on(Duration(milliseconds: 100)),
        HapticSegment.on(Duration(milliseconds: 50), strength: 0.5),
      ], nearest: HapticKind.light),
    );
    expect(navigator.asked, [
      [0, 30, 150],
    ]);
  });

  test('a pattern that is never on asks for nothing', () {
    opened()!.playPattern(const HapticPattern([], nearest: HapticKind.light));
    expect(navigator.asked, isEmpty);
  });

  test('an untouched page asks for nothing', () {
    final player = opened()!;
    navigator.touched(wasTouched: false);
    player.playPattern(notice);
    expect(navigator.asked, isEmpty);
    navigator.touched(wasTouched: true);
    player.playPattern(notice);
    expect(navigator.asked, hasLength(1));
  });

  test('the kinds are silent', () {
    final player = opened()!;
    HapticKind.values.forEach(player.play);
    expect(navigator.asked, isEmpty);
  });

  test('a host gives kinds and patterns lengths of its own', () {
    final player = WebHapticPlayer.open(
      lengthsOf: (kind) => [Duration(milliseconds: kind.index + 1)],
      patternOf: (_) => const [Duration(milliseconds: 9)],
    );
    expect(player, isNotNull);
    player!
      ..play(HapticKind.light)
      ..playPattern(notice);
    expect(navigator.asked, [
      [2],
      [9],
    ]);
  });

  test('a browser that cannot vibrate has a player without haptics', () {
    navigator.cannotVibrate();
    expect(WebHapticPlayer.open(), isNull);
    for (final arbiter in [null, FakeSoundArbiter()]) {
      final player = PlatformHapticPlayer.forPlatform(arbiter: arbiter);
      expect(player, isA<NoHapticPlayer>());
      expect(player.patternSupport, HapticPatternSupport.none);
    }
  });
}
