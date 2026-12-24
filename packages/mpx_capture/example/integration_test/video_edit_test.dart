import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data' show BytesBuilder;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/testing.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

/// Edited videos through the platform's transcoder, on a real device, held to
/// what Flutter draws for the same edit.
///
/// `pattern.mp4` is 640 x 360, 2 s at 30 frames a second, a key frame every
/// second, with sound: a gradient that differs in every corner, a dark grid
/// that shows a shift of a pixel, and over them a white bar that moves 8 px a
/// frame. `pattern_turned.mp4` is the same samples with
/// a quarter turn on the track, `pattern_hlg.mp4` the same picture in HLG,
/// `pattern_60fps.mp4` at 60 frames a second,
/// and `pattern_<n>.png` its frame n. H.264 clips here are Main profile: a
/// simulator decodes High with wrong colours. The app must stay in front:
/// in the background Flutter draws nothing and the comparisons wait forever.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const transcoder = PlatformTranscoder();
  const frame = MediaDimensions(640, 360);
  final overlayId = RecipeAssetId('overlay.png');
  final applies = Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  // Keeps the outputs, to look at them.
  const keep = bool.fromEnvironment('KEEP_OUTPUTS');

  late Directory temp;
  var outputs = 0;

  Future<String> asset(String name) async {
    final file = File('${temp.path}/$name');
    if (!file.existsSync()) {
      final data = await rootBundle.load('assets/$name');
      file.writeAsBytesSync(data.buffer.asUint8List());
    }
    return file.path;
  }

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('mpx_video_edit_');
    if (keep) debugPrint('VIDEO_EDIT_OUTPUTS ${temp.path}');
    for (final name in ['pattern.mp4', 'pattern_turned.mp4']) {
      await asset(name);
    }
    File('${temp.path}/notes.txt').writeAsStringSync('not a video');
  });
  tearDownAll(() {
    if (!keep) temp.deleteSync(recursive: true);
  });

  TranscoderContract.run(
    () => TranscoderHarness(
      transcoder: transcoder,
      source: '${temp.path}/pattern.mp4',
      notAVideo: '${temp.path}/notes.txt',
      outputDirectory: temp.path,
      reprobeOutputs: true,
      appliesEdits: applies,
      appliesTone: Platform.isIOS || Platform.isMacOS,
    ),
  );

  group('through preparation', () {
    MediaPreparationContract.run(() {
      final input = '${temp.path}/pattern.mp4';
      return MediaPreparationHarness(
        preparation: CaptureMediaPreparation(
          preparer: MediaPreparer(
            codec: const PlatformPreparationCodec(),
            transcoder: transcoder,
            outputDirectory: '${temp.path}/prepared',
          ),
          policy: PreparationPolicy.$IOS,
        ),
        input: PreparationInput(input),
        intent: const PreparationIntent.video(preset: CompressionPreset.low),
        unpreparable: PreparationInput('${temp.path}/notes.txt'),
        edited: PreparationInput(
          input,
          edits: PreparationEdits(
            recipe: EditRecipe(
              source: const RecipeSource(frame),
              geometry: GeometryPart.full(frame).copyWith(quarterTurns: 1),
            ),
            directory: temp.path,
          ),
        ),
        settle: () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    });
  });

  if (!applies) return;

  Future<CaptureOutput> export(
    String source, {
    MediaDimensions size = frame,
    GeometryPart? geometry,
    VideoPart? video,
    RecipeAssetId? overlay,
    CompressionPreset? preset,
  }) async {
    final job = transcoder.compress(
      TranscodeRequest(
        sourcePath: await asset(source),
        outputPath: '${temp.path}/out_${outputs++}.mp4',
        preset: preset,
        edits: PreparationEdits(
          recipe: EditRecipe(
            source: RecipeSource(size),
            geometry: geometry,
            video: video,
          ),
          overlay: overlay,
          directory: temp.path,
        ),
      ),
    );
    final output = await job.output;
    final probed = await transcoder.probe(output.path);
    expect(probed.dimensions, output.dimensions, reason: 'as displayed');
    return output;
  }

  Future<ui.Image> decoded(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    return (await codec.getNextFrame()).image;
  }

  Future<ui.Image> sourceFrame(int number) async =>
      decoded(File(await asset('pattern_$number.png')).readAsBytesSync());

  // A JPEG without its colour profile (its APP2 segments). A still taken from
  // a video says BT.709, and decoding by that would change the stored values
  // the test compares; Flutter shows a video's frames unmanaged.
  Uint8List withoutProfile(Uint8List jpeg) {
    final kept = BytesBuilder()..add(jpeg.sublist(0, 2));
    var at = 2;
    while (jpeg[at + 1] != 0xDA) {
      final end = at + 2 + (jpeg[at + 2] << 8 | jpeg[at + 3]);
      if (jpeg[at + 1] != 0xE2) kept.add(jpeg.sublist(at, end));
      at = end;
    }
    return (kept..add(jpeg.sublist(at))).takeBytes();
  }

  Future<ui.Image> firstFrame(String path) async {
    final still = await const PlatformPreparationCodec().videoThumbnail(
      path,
      const ThumbnailSpec(side: 4096, quality: 100),
    );
    return decoded(withoutProfile(still.bytes!));
  }

  // The overlay an editor would draw: opaque, half-transparent and empty
  // parts, none of them symmetric.
  Future<ui.Image> drawOverlay(MediaDimensions size, {double scale = 1}) {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..scale(scale)
      ..drawRect(
        const ui.Rect.fromLTWH(120, 60, 100, 60),
        ui.Paint()..color = const ui.Color(0xFF00C853),
      )
      ..drawRect(
        const ui.Rect.fromLTWH(160, 150, 160, 120),
        ui.Paint()..color = const ui.Color(0x80FF2D55),
      );
    return recorder.endRecording().toImage(
      (size.width * scale).round(),
      (size.height * scale).round(),
    );
  }

  Future<RecipeAssetId> saveOverlay(ui.Image image) async {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File(
      '${temp.path}/${overlayId.value}',
    ).writeAsBytesSync(data!.buffer.asUint8List());
    return overlayId;
  }

  // What the editor shows: the frame and the overlay in source space under
  // the geometry, by its documented order.
  Future<ui.Image> preview(
    ui.Image source,
    CaptureOutput output, {
    GeometryPart? geometry,
    ui.Image? overlay,
  }) {
    final size = MediaDimensions(source.width, source.height);
    final part = geometry ?? GeometryPart.full(size);
    final kept = part.size;
    final (width, height) = part.quarterTurns.isOdd
        ? (kept.height, kept.width)
        : (kept.width, kept.height);
    final whole = ui.Rect.fromLTWH(
      0,
      0,
      source.width.toDouble(),
      source.height.toDouble(),
    );
    final paint = ui.Paint()..filterQuality = ui.FilterQuality.medium;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..scale(
        output.dimensions.width / width,
        output.dimensions.height / height,
      )
      ..translate(width / 2, height / 2)
      ..rotate(part.quarterTurns * math.pi / 2)
      ..scale(part.mirrored ? -1 : 1, 1)
      ..rotate(part.angle.radians)
      ..translate(-part.center.x, -part.center.y)
      ..drawImage(source, ui.Offset.zero, paint);
    if (overlay != null) {
      canvas.drawImageRect(
        overlay,
        ui.Rect.fromLTWH(
          0,
          0,
          overlay.width.toDouble(),
          overlay.height.toDouble(),
        ),
        whole,
        paint,
      );
    }
    return recorder.endRecording().toImage(
      output.dimensions.width,
      output.dimensions.height,
    );
  }

  // The mean difference of a byte, of 255, with [actual] shifted by (dx, dy).
  double difference(
    ByteData expected,
    ByteData actual,
    int width,
    int height,
    int dx,
    int dy,
  ) {
    var sum = 0;
    var count = 0;
    for (var y = 3; y < height - 3; y++) {
      for (var x = 3; x < width - 3; x++) {
        final a = (y * width + x) * 4;
        final b = ((y + dy) * width + x + dx) * 4;
        for (var channel = 0; channel < 3; channel++) {
          sum += (expected.getUint8(a + channel) - actual.getUint8(b + channel))
              .abs();
          count++;
        }
      }
    }
    return sum / count;
  }

  // The place must match to the pixel. The values may differ by what the
  // encoder does to the grid and the moving bar, up to 5 here; dropping the
  // overlay or showing the next frame costs more.
  Future<void> expectShows(CaptureOutput output, ui.Image expected) async {
    final actual = await firstFrame(output.path);
    expect((actual.width, actual.height), (expected.width, expected.height));
    final a = (await expected.toByteData())!;
    final b = (await actual.toByteData())!;
    var best = (double.infinity, 0, 0);
    for (var dy = -2; dy <= 2; dy++) {
      for (var dx = -2; dx <= 2; dx++) {
        final mean = difference(a, b, actual.width, actual.height, dx, dy);
        if (mean < best.$1) best = (mean, dx, dy);
      }
    }
    debugPrint(
      'VIDEO_EDIT ${output.path.split('/').last} ${output.dimensions} '
      '${output.duration} mean ${best.$1.toStringAsFixed(2)} '
      'at ${best.$2}, ${best.$3}',
    );
    expect((best.$2, best.$3), (0, 0), reason: 'mean ${best.$1}');
    expect(best.$1, lessThan(6));
  }

  group('an edited video shows what the editor showed', () {
    // One row, one kind of edit; the last is all of them.
    final cases = <String, (GeometryPart?, CompressionPreset?)>{
      'overlay alone': (null, null),
      'crop': (
        GeometryPart(center: SourcePoint(250, 170), size: SourceSize(320, 240)),
        null,
      ),
      'quarter turn': (
        GeometryPart.full(frame).copyWith(quarterTurns: 1),
        null,
      ),
      'three quarter turns': (
        GeometryPart.full(frame).copyWith(quarterTurns: 3),
        null,
      ),
      'mirror': (GeometryPart.full(frame).copyWith(mirrored: true), null),
      'free angle': (
        GeometryPart(
          center: SourcePoint(280, 180),
          size: SourceSize(320, 200),
          angle: EditAngle.degrees(17),
        ),
        null,
      ),
      'scaled down': (null, CompressionPreset.tiny),
      'crop, angle, mirror, quarter turn, scaled': (
        GeometryPart(
          center: SourcePoint(300, 180),
          size: SourceSize(460, 230),
          angle: EditAngle.degrees(-9),
          mirrored: true,
          quarterTurns: 1,
        ),
        CompressionPreset.tiny,
      ),
    };
    for (final MapEntry(key: name, value: (geometry, preset))
        in cases.entries) {
      test(name, () async {
        final overlay = await drawOverlay(frame);
        final output = await export(
          'pattern.mp4',
          geometry: geometry,
          preset: preset,
          overlay: await saveOverlay(overlay),
        );
        expect(output.reencoded, isTrue);
        await expectShows(
          output,
          await preview(
            await sourceFrame(0),
            output,
            geometry: geometry,
            overlay: overlay,
          ),
        );
      });
    }

    test('an overlay of another resolution covers the frame', () async {
      final overlay = await drawOverlay(frame, scale: 2);
      final output = await export(
        'pattern.mp4',
        overlay: await saveOverlay(overlay),
      );
      await expectShows(
        output,
        await preview(await sourceFrame(0), output, overlay: overlay),
      );
    });

    test('a turned track is edited upright', () async {
      const upright = MediaDimensions(360, 640);
      final stored = await sourceFrame(0);
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
        ..translate(360, 0)
        ..rotate(math.pi / 2)
        ..drawImage(stored, ui.Offset.zero, ui.Paint());
      final source = await recorder.endRecording().toImage(360, 640);
      final overlay = await drawOverlay(upright);
      final geometry = GeometryPart(
        center: SourcePoint(190, 250),
        size: SourceSize(300, 400),
      );
      final output = await export(
        'pattern_turned.mp4',
        size: upright,
        geometry: geometry,
        overlay: await saveOverlay(overlay),
      );
      expect(output.dimensions, const MediaDimensions(300, 400));
      await expectShows(
        output,
        await preview(source, output, geometry: geometry, overlay: overlay),
      );
    });
  });

  // The mean colour of a square of [side] pixels about (x, y).
  Future<List<double>> colorAt(ui.Image image, int x, int y, int side) async {
    final data = (await image.toByteData())!;
    final sum = [0.0, 0.0, 0.0];
    for (var row = y - side ~/ 2; row < y + side ~/ 2; row++) {
      for (var column = x - side ~/ 2; column < x + side ~/ 2; column++) {
        final at = (row * image.width + column) * 4;
        for (var channel = 0; channel < 3; channel++) {
          sum[channel] += data.getUint8(at + channel);
        }
      }
    }
    return [for (final value in sum) value / (side * side)];
  }

  // Means over a flat area, which a frame's mean difference would hide: a
  // half-transparent colour mixed with its alpha counted twice comes out
  // about 60 darker in red here, and an overlay sampled over its empty
  // neighbours gets a dark rim.
  for (final (scale, name) in [
    (1.0, 'its own size'),
    (2.0, 'twice its size'),
    (0.5, 'half its size'),
  ]) {
    test('an overlay drawn at $name keeps its colours', () async {
      final overlay = await drawOverlay(frame, scale: scale);
      final output = await export(
        'pattern.mp4',
        overlay: await saveOverlay(overlay),
      );
      final expected = await preview(
        await sourceFrame(0),
        output,
        overlay: overlay,
      );
      final actual = await firstFrame(output.path);
      for (final (place, x, y, side) in [
        ('opaque', 170, 90, 24),
        ('half', 240, 210, 24),
        ('rim of the opaque part', 120, 90, 6),
        ('rim of the half part', 320, 210, 6),
        ('beside it', 420, 210, 24),
      ]) {
        final a = await colorAt(expected, x, y, side);
        final b = await colorAt(actual, x, y, side);
        debugPrint('VIDEO_EDIT overlay x$scale $place $a $b');
        for (var channel = 0; channel < 3; channel++) {
          expect(b[channel], closeTo(a[channel], 12), reason: '$place: $a $b');
        }
      }
    });
  }

  test('progress grows to the end, one report is final', () async {
    final job = transcoder.compress(
      TranscodeRequest(
        sourcePath: await asset('pattern.mp4'),
        outputPath: '${temp.path}/out_${outputs++}.mp4',
        preset: null,
        edits: PreparationEdits(
          recipe: EditRecipe(
            source: const RecipeSource(frame),
            geometry: GeometryPart.full(frame).copyWith(quarterTurns: 1),
          ),
          overlay: await saveOverlay(await drawOverlay(frame)),
          directory: temp.path,
        ),
      ),
    );
    final reports = <CaptureProgress>[];
    job.progress.listen(reports.add);
    await job.output;
    expect(reports.where((report) => report.isFinal), hasLength(1));
    expect(reports.last.isFinal, isTrue);
    expect(reports.map((report) => report.fraction), isSorted);
  });

  // Early, while the edit's files are read, and later, while it is encoded.
  for (final wait in [Duration.zero, const Duration(milliseconds: 60)]) {
    test('a cancel after ${wait.inMilliseconds} ms leaves no file, and the '
        'next export runs', () async {
      final path = '${temp.path}/cancelled_${outputs++}.mp4';
      final job = transcoder.compress(
        TranscodeRequest(
          sourcePath: await asset('pattern_60fps.mp4'),
          outputPath: path,
          preset: null,
          edits: PreparationEdits(
            recipe: EditRecipe(
              source: const RecipeSource(frame),
              geometry: GeometryPart.full(frame).copyWith(mirrored: true),
              video: VideoPart(
                trim: VideoTrim(
                  const Duration(milliseconds: 105),
                  const Duration(seconds: 1),
                ),
              ),
            ),
            overlay: await saveOverlay(await drawOverlay(frame, scale: 2)),
            directory: temp.path,
          ),
        ),
      );
      final ended = expectLater(job.output, throwsA(isA<CaptureCancelled>()));
      await Future<void>.delayed(wait);
      await job.cancel();
      await ended;
      await export(
        'pattern.mp4',
        geometry: GeometryPart.full(frame).copyWith(mirrored: true),
      );
      // Not before: Apple's side deletes it shortly after the cancel returns.
      expect(File(path).existsSync(), isFalse);
    });
  }

  group('trim and sound', () {
    final trim = VideoTrim(
      const Duration(milliseconds: 700),
      const Duration(milliseconds: 1500),
    );

    test('an encoded trim starts on its frame', () async {
      final geometry = GeometryPart.full(frame).copyWith(mirrored: true);
      final output = await export(
        'pattern.mp4',
        geometry: geometry,
        video: VideoPart(trim: trim),
      );
      final probed = await transcoder.probe(output.path);
      expect(output.duration, trim.duration);
      expect(
        (probed.duration - trim.duration).inMilliseconds.abs(),
        lessThan(40),
      );
      expect(probed.hasAudio, isTrue);
      await expectShows(
        output,
        await preview(await sourceFrame(21), output, geometry: geometry),
      );
    });

    test('a trim between two frames starts on the one that shows', () async {
      final geometry = GeometryPart.full(frame).copyWith(mirrored: true);
      final output = await export(
        'pattern.mp4',
        geometry: geometry,
        video: VideoPart(
          trim: VideoTrim(
            const Duration(milliseconds: 715),
            const Duration(milliseconds: 1500),
          ),
        ),
      );
      await expectShows(
        output,
        await preview(await sourceFrame(21), output, geometry: geometry),
      );
      final probed = await transcoder.probe(output.path);
      expect(output.duration, const Duration(milliseconds: 785));
      expect(probed.duration.inMilliseconds, closeTo(785, 40));
      expect(probed.hasAudio, isTrue);
    });

    test('a trim of the end alone copies the samples', () async {
      final end = VideoTrim(Duration.zero, trim.end);
      final output = await export('pattern.mp4', video: VideoPart(trim: end));
      final probed = await transcoder.probe(output.path);
      expect(output.reencoded, isFalse);
      expect(probed.hasAudio, isTrue);
      expect(output.dimensions, frame);
      expect(
        (probed.duration - end.duration).inMilliseconds.abs(),
        lessThan(100),
      );
    });

    test('a trim of the start is encoded: the cut frames are gone', () async {
      final output = await export('pattern.mp4', video: VideoPart(trim: trim));
      expect(output.reencoded, isTrue);
      expect(output.dimensions, frame);
    });

    test('a mute alone copies the samples without the sound', () async {
      for (final (source, size) in [
        ('pattern.mp4', frame),
        ('pattern_turned.mp4', const MediaDimensions(360, 640)),
      ]) {
        final output = await export(
          source,
          size: size,
          video: const VideoPart(muted: true),
        );
        expect(output.reencoded, isFalse);
        expect(output.dimensions, size);
        final probed = await transcoder.probe(output.path);
        expect(probed.hasAudio, isFalse);
        expect(probed.duration, const Duration(seconds: 2));
      }
    });

    test('an encoded video goes without sound when muted', () async {
      final output = await export(
        'pattern.mp4',
        geometry: GeometryPart.full(frame).copyWith(quarterTurns: 2),
        video: const VideoPart(muted: true),
      );
      expect((await transcoder.probe(output.path)).hasAudio, isFalse);
    });
  });

  // 60 frames a second, and half a second of sound past the last frame.
  test('frames are held to the plan, the last one to the end', () async {
    final output = await export(
      'pattern_60fps.mp4',
      geometry: GeometryPart.full(frame).copyWith(mirrored: true),
    );
    final probed = await transcoder.probe(output.path);
    expect(probed.frameRate, lessThanOrEqualTo(59.5));
    expect(probed.duration.inMilliseconds, closeTo(1500, 40));
    expect(probed.hasAudio, isTrue);
  });

  test('an HDR source that is only compressed is SDR H.264 too', () async {
    final output = await transcoder
        .compress(
          TranscodeRequest(
            sourcePath: await asset('pattern_hlg.mp4'),
            outputPath: '${temp.path}/out_${outputs++}.mp4',
            preset: CompressionPreset.tiny,
          ),
        )
        .output;
    expect((await transcoder.probe(output.path)).codec, SourceCodec.h264);
  });

  test('an HDR source comes out as SDR H.264', () async {
    final output = await export(
      'pattern_hlg.mp4',
      video: VideoPart(
        trim: VideoTrim(Duration.zero, const Duration(seconds: 1)),
      ),
    );
    expect(output.reencoded, isTrue);
    expect((await transcoder.probe(output.path)).codec, SourceCodec.h264);
    // A picture, not a black or a blown-out frame.
    final data = (await (await firstFrame(output.path)).toByteData())!;
    var sum = 0;
    for (var i = 0; i < data.lengthInBytes; i += 4) {
      sum += data.getUint8(i + 1);
    }
    expect(sum / (data.lengthInBytes / 4), inInclusiveRange(40, 215));
  });

  test('a missing overlay fails the job and leaves no file', () async {
    final path = '${temp.path}/no_overlay.mp4';
    final job = transcoder.compress(
      TranscodeRequest(
        sourcePath: await asset('pattern.mp4'),
        outputPath: path,
        preset: null,
        edits: PreparationEdits(
          recipe: EditRecipe(source: const RecipeSource(frame)),
          overlay: RecipeAssetId('gone.png'),
          directory: temp.path,
        ),
      ),
    );
    await expectLater(job.output, throwsA(isA<CaptureFailed>()));
    expect(File(path).existsSync(), isFalse);
  });
}

final Matcher isSorted = predicate<Iterable<double>>((values) {
  final list = values.toList();
  return [
    for (var i = 1; i < list.length; i++) list[i] >= list[i - 1],
  ].every((grows) => grows);
}, 'never goes back');
