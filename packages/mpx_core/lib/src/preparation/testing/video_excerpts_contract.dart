import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/edit/video_part.dart';
import 'package:mpx_core/src/preparation/media_preparation.dart';
import 'package:mpx_core/src/preparation/preparation_edits.dart';
import 'package:mpx_core/src/preparation/video_excerpts.dart';

/// What a [VideoExcerpts] contract run needs besides the implementation.
final class VideoExcerptsHarness {
  /// Creates a harness around [excerpts].
  const VideoExcerptsHarness({
    required this.excerpts,
    required this.path,
    required this.unreadable,
    required this.edits,
    required this.filesHeld,
    this.settle = _idle,
    this.dispose,
  });

  /// The implementation under test.
  final VideoExcerpts excerpts;

  /// A video of at least two seconds.
  final String path;

  /// A path without a video.
  final String unreadable;

  /// Edits of [path] that change its picture.
  final PreparationEdits edits;

  /// How many files of excerpts there are now.
  final int Function() filesHeld;

  /// Lets the implementation's work run. Called until each excerpt under test
  /// ends.
  final Future<void> Function() settle;

  /// Releases what the harness made.
  final Future<void> Function()? dispose;

  static Future<void> _idle() => Future<void>.delayed(Duration.zero);
}

/// The contract every [VideoExcerpts] meets: a file until it is released, a
/// typed failure, and nothing left behind on any way out.
abstract final class VideoExcerptsContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<VideoExcerptsHarness> Function() create) {
    group('VideoExcerpts contract', () {
      late VideoExcerptsHarness harness;
      setUp(() async => harness = await create());
      tearDown(() async => harness.dispose?.call());

      VideoExcerpt make([String? path]) => harness.excerpts.make(
        path ?? harness.path,
        edits: harness.edits,
        range: VideoTrim(
          const Duration(milliseconds: 500),
          const Duration(milliseconds: 1500),
        ),
      );

      // The file, or the error.
      Future<Object> outcome(VideoExcerpt excerpt) async {
        Object? settled;
        excerpt.file
            .then<void>(
              (file) => settled = file,
              onError: (Object error) => settled = error,
            )
            .ignore();
        for (var round = 0; round < 1000 && settled == null; round++) {
          await harness.settle();
        }
        return settled ?? fail('the excerpt never ended');
      }

      test('has a file until it is released', () async {
        final excerpt = make();
        expect(await outcome(excerpt), isA<String>());
        expect(harness.filesHeld(), 1);
        await excerpt.release();
        await excerpt.release();
        expect(harness.filesHeld(), 0);
      });

      test('released while it is made it leaves nothing', () async {
        final excerpt = make();
        await excerpt.release();
        expect(await outcome(excerpt), const PreparationCancelled());
        await harness.settle();
        expect(harness.filesHeld(), 0);
      });

      test('one that cannot be read fails and leaves nothing', () async {
        final excerpt = make(harness.unreadable);
        expect(await outcome(excerpt), isA<PreparationFailed>());
        expect(harness.filesHeld(), 0);
        await excerpt.release();
      });

      test('a failure nobody listens to is no loose error', () async {
        final excerpt = make(harness.unreadable);
        await harness.settle();
        await excerpt.release();
      });

      test('two are apart', () async {
        final (one, two) = (make(), make());
        final files = {await outcome(one), await outcome(two)};
        expect(files, hasLength(2));
        await one.release();
        expect(harness.filesHeld(), 1);
        await two.release();
        expect(harness.filesHeld(), 0);
      });
    });
  }
}
