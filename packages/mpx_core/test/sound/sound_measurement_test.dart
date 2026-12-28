import 'dart:async';
import 'dart:developer';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

/// The native side of the probe as the channel sees it.
final class _NativeProbe {
  _NativeProbe(this.channel) {
    _messenger.setMockMethodCallHandler(channel, _answer);
  }

  final MethodChannel channel;
  final List<String> calls = [];
  Duration clockOffset = Duration.zero;
  int? askedAt;
  bool onMain = false;
  Completer<Map<String, Object?>>? _waitsForPause;

  TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Future<Object?> _answer(MethodCall call) async {
    calls.add(call.method);
    final arguments = call.arguments;
    switch (call.method) {
      case 'now':
        return Timeline.now + clockOffset.inMicroseconds;
      case 'apply':
        return {'given': true, 'took': 1500, 'onMain': onMain};
      case 'provoke':
        final event = (arguments as Map)['event'];
        if (arguments['natively'] == true) {
          return {'event': event, 'paused': 100, 'silent': 9000};
        }
        final waits = _waitsForPause = Completer();
        unawaited(_tell('began', event as String));
        final trip = await waits.future;
        await _tell('ended', event);
        return {'event': event, ...trip};
      case 'pause':
        _waitsForPause?.complete({'paused': 2000, 'silent': 11000});
        _waitsForPause = null;
      case 'sample':
        askedAt = arguments as int;
        return 25000;
      case 'platform':
        return {
          'facts': {'system': 'a test'},
          'figures': {
            'activation': [1000, 3000, 2000],
          },
        };
    }
    return null;
  }

  Future<void> _tell(String what, String event) =>
      _messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(what, event)),
        (_) {},
      );

  void close() => _messenger.setMockMethodCallHandler(channel, null);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SoundFigure', () {
    test('tells the middle, the 95th of a hundred and the worst', () {
      final figure = SoundFigure('trip', [
        for (var i = 100; i > 0; i--) Duration(microseconds: i * 1000),
      ]);
      expect(figure.median, const Duration(milliseconds: 50));
      expect(figure.p95, const Duration(milliseconds: 95));
      expect(figure.worst, const Duration(milliseconds: 100));
      expect('$figure', '| trip | 100 | 50.00 | 95.00 | 100.00 |');
    });

    test('one value is all three', () {
      final figure = SoundFigure('one', const [Duration(milliseconds: 7)]);
      expect(figure.median, figure.worst);
      expect(figure.p95, figure.worst);
    });
  });

  group('SoundMeasurement', () {
    late _NativeProbe native;
    late SoundProbe probe;

    setUp(() {
      const channel = MethodChannel('test.mpx.sound_probe');
      native = _NativeProbe(channel);
      probe = SoundProbe(channel: channel);
      addTearDown(native.close);
    });

    SoundMeasurement measurement() {
      final measurement = SoundMeasurement(
        probe: probe,
        policy: SoundPolicies.ios,
        times: 2,
      );
      addTearDown(measurement.dispose);
      return measurement;
    }

    test(
      'a pause by the verdict goes up, through the arbiter and down',
      () async {
        final figures = await measurement().trips(
          event: SoundSystemEvent.interruption,
          natively: false,
          load: SoundLoad.idle,
        );
        expect(native.calls.where((call) => call == 'pause'), hasLength(2));
        expect(
          [for (final figure in figures) figure.values],
          [
            List.filled(2, const Duration(milliseconds: 2)),
            List.filled(2, const Duration(milliseconds: 11)),
          ],
        );
      },
    );

    test('a native pause asks nobody', () async {
      final figures = await measurement().trips(
        event: SoundSystemEvent.outputGone,
        natively: true,
        load: SoundLoad.idle,
      );
      expect(native.calls, isNot(contains('pause')));
      expect(figures.first.worst, const Duration(microseconds: 100));
    });

    test('a sample is measured at rest, beside music and after the '
        'release', () async {
      final figures = await measurement().samples();
      expect(figures, hasLength(4));
      expect(native.calls.where((call) => call == 'sample'), hasLength(8));
    });

    test('the platform goes to rest after the policy says, with a sample '
        'before and after', () async {
      final figures = await measurement().rest();
      expect(
        figures.first.values,
        everyElement(greaterThan(const Duration(milliseconds: 990))),
      );
    });

    test("a sample's start is told in the platform's own clock", () async {
      native.clockOffset = const Duration(hours: 3);
      final before = Timeline.now;
      await measurement().samples();
      final offset = Duration(microseconds: native.askedAt! - before);
      expect(offset, greaterThan(const Duration(hours: 3)));
      expect(offset, lessThan(const Duration(hours: 3, minutes: 1)));
    });

    test('a session call on the main thread is a defect', () {
      native.onMain = true;
      expect(
        probe.apply(const SoundDecision.rest(SoundResting.ambient)),
        throwsStateError,
      );
    });

    test('the platform tells its own figures and facts', () async {
      final report = await probe.platform();
      expect(report.facts, {'system': 'a test'});
      expect(report.figures.single.median, const Duration(milliseconds: 2));
    });

    test('a whole run tells each of its steps before it begins', () async {
      final steps = <(int, int)>[];
      await measurement().run(onStep: (step, of) => steps.add((step, of)));
      expect(steps, [for (var step = 1; step <= 19; step++) (step, 19)]);
    });

    test('is not there where nothing answers', () async {
      native.close();
      expect(await probe.isThere, isFalse);
    });
  });
}
