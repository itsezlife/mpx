import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/testing.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

const _source = SourceVideo(
  dimensions: MediaDimensions(1920, 1080),
  duration: Duration(seconds: 3),
  codec: SourceCodec.h264,
  videoBitrate: 8000000,
);

void main() {
  late Directory temp;
  late FakeTranscoder transcoder;
  late CaptureVideoExcerpts excerpts;
  late PreparationEdits edits;

  int filesHeld() => Directory(excerpts.outputDirectory).existsSync()
      ? Directory(excerpts.outputDirectory).listSync().length
      : 0;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('mpx_excerpts_');
    transcoder = FakeTranscoder(sources: {'/clip.mp4': _source});
    excerpts = CaptureVideoExcerpts(
      transcoder: transcoder,
      outputDirectory: '${temp.path}/not/there/yet',
    );
    edits = PreparationEdits(
      recipe: EditRecipe(
        source: RecipeSource(_source.dimensions, duration: _source.duration),
      ),
      settings: const ExportSettings(videoStep: CompressionPreset.low),
      directory: temp.path,
    );
  });
  tearDown(() => temp.deleteSync(recursive: true));

  VideoExcerptsContract.run(
    () => VideoExcerptsHarness(
      excerpts: excerpts,
      path: '/clip.mp4',
      unreadable: '/notes.txt',
      edits: edits,
      filesHeld: filesHeld,
    ),
  );

  test('is made by the plan of the export', () async {
    final range = VideoTrim(
      const Duration(seconds: 1),
      const Duration(seconds: 2),
    );
    final excerpt = excerpts.make('/clip.mp4', edits: edits, range: range);
    await excerpt.file;
    expect(
      transcoder.plans.single,
      TranscodePlan.of(_source, edits: edits, excerpt: range),
    );
    await excerpt.release();
  });

  test(
    'gives way to an export without a file or an error of its own',
    () async {
      // Slow enough to be under way when the export comes.
      transcoder = FakeTranscoder(
        sources: {'/clip.mp4': _source},
        stepDelay: const Duration(milliseconds: 20),
      );
      excerpts = CaptureVideoExcerpts(
        transcoder: transcoder,
        outputDirectory: excerpts.outputDirectory,
      );
      final excerpt = excerpts.make(
        '/clip.mp4',
        edits: edits,
        range: VideoTrim(Duration.zero, const Duration(seconds: 1)),
      );
      while (transcoder.requests.isEmpty) {
        await Future<void>.delayed(Duration.zero);
      }
      final export = transcoder.compress(
        TranscodeRequest(
          sourcePath: '/clip.mp4',
          outputPath: '${temp.path}/sent.mp4',
          preset: CompressionPreset.low,
        ),
      );
      await expectLater(excerpt.file, throwsA(isA<PreparationException>()));
      await export.output;
      expect(filesHeld(), 0);
    },
  );
}
