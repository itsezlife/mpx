import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/session/session.dart';

/// What every [EditFiles] must do.
abstract final class EditFilesContract {
  /// Runs the contract as a test group over the empty places [create] makes.
  static void run(FutureOr<EditFiles> Function() create) {
    group('EditFiles contract', () {
      final one = RecipeAssetId('one.png');
      final other = RecipeAssetId('other.png');
      final bytes = Uint8List.fromList([1, 2, 3]);

      test('has nothing at first, and nothing to delete', () async {
        final files = await create();

        expect(await files.list(), isEmpty);
        await files.delete({one});
        expect(await files.sweep(keep: {one}), isEmpty);
      });

      test('keeps what was written, also over an old file', () async {
        final files = await create();
        await files.prepare();
        await files.write(one, bytes);
        await files.write(one, Uint8List.fromList([4]));
        await files.write(other, bytes);

        expect(await files.list(), {one, other});
      });

      test('can be written to without being made ready first', () async {
        final files = await create();
        await files.write(one, bytes);

        expect(await files.list(), {one});
      });

      test('deletes the named files and no other', () async {
        final files = await create();
        await files.write(one, bytes);
        await files.write(other, bytes);
        await files.delete({one, RecipeAssetId('none.png')});

        expect(await files.list(), {other});
      });

      test('a sweep leaves what is kept and says what went', () async {
        final files = await create();
        await files.write(one, bytes);
        await files.write(other, bytes);

        expect(await files.sweep(keep: {one, RecipeAssetId('none.png')}), {
          other,
        });
        expect(await files.list(), {one});
      });

      test('a file that is not there fails when it is read', () async {
        final files = await create();

        await expectLater(
          files.sourceOf(one).load((size) => size),
          throwsA(isA<EditRenderFailed>()),
        );
      });
    });
  }
}
