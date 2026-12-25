import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

void main() {
  group('CancellationToken', () {
    test('starts not cancelled', () {
      expect(CancellationToken().isCancelled, isFalse);
    });

    test('runs its callbacks once when cancelled', () {
      final token = CancellationToken();
      var calls = 0;
      token.onCancel(() => calls++);

      token.cancel();
      token.cancel();

      expect(token.isCancelled, isTrue);
      expect(calls, 1);
    });

    test('runs a callback added after cancellation at once', () {
      final token = CancellationToken()..cancel();
      var calls = 0;

      token.onCancel(() => calls++);

      expect(calls, 1);
    });

    test('a callback taken back is not run and not held, one of the same '
        'function twice only once', () {
      final token = CancellationToken();
      var calls = 0;
      void callback() => calls++;
      final remove = token.onCancel(callback);
      token.onCancel(callback);
      remove();
      remove();

      token.cancel();
      expect(calls, 1);
      // Nothing to take back any more.
      remove();
      token.onCancel(callback)();
      expect(calls, 2);
    });

    group('reports a throwing callback to FlutterError', () {
      final reported = <Object>[];
      FlutterExceptionHandler? previous;

      setUp(() {
        reported.clear();
        previous = FlutterError.onError;
        FlutterError.onError = (details) => reported.add(details.exception);
      });
      tearDown(() => FlutterError.onError = previous);

      test('a callback that throws does not stop the others', () {
        final token = CancellationToken();
        var reached = false;
        token
          ..onCancel(() => throw StateError('listener bug'))
          ..onCancel(() => reached = true);

        token.cancel();

        expect(reached, isTrue);
        expect(token.isCancelled, isTrue);
        expect(reported.single, isStateError);
      });

      test('a callback added after cancellation that throws is reported', () {
        final token = CancellationToken()..cancel();

        token.onCancel(() => throw StateError('late listener bug'));

        expect(reported.single, isStateError);
      });
    });
  });
}
