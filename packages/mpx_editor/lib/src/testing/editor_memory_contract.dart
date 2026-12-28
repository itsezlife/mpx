import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/src/policy/editor_memory.dart';

/// What every [EditorMemory] must do.
abstract final class EditorMemoryContract {
  /// Runs the contract as a test group over the empty memories [create]
  /// makes.
  static void run(EditorMemory Function() create) {
    group('EditorMemory contract', () {
      test('knows nothing at first', () async {
        expect(await create().read('video.step'), isNull);
      });

      test('gives back what was written last, per key', () async {
        final memory = create();
        await memory.write('video.step', 'medium');
        await memory.write('video.step.4', 'high');
        await memory.write('video.step', 'low');

        expect(await memory.read('video.step'), 'low');
        expect(await memory.read('video.step.4'), 'high');
      });
    });
  }
}
