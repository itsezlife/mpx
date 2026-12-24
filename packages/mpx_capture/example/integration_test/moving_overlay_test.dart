import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:http_bytes_cache/native_reader.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/native.dart';

/// What moves over a video, and the video of a photo, through the platform's
/// transcoder on a real device: the frame of every loop at every time, held to
/// [FrameLoop.frameAt], and the picture, held to what Flutter draws.
///
/// `pattern.mp4` is described in `video_edit_test.dart`. The app must stay in
/// front, as there.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const transcoder = PlatformTranscoder();
  const frame = MediaDimensions(640, 360);
  // Keeps the outputs, to look at them.
  const keep = bool.fromEnvironment('KEEP_OUTPUTS');

  late Directory temp;
  late _Frames frames;
  var count = 0;

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('mpx_moving_');
    if (keep) debugPrint('MOVING_OUTPUTS ${temp.path}');
    for (final name in ['pattern.mp4', 'pattern_0.png', 'pattern_21.png']) {
      final data = await rootBundle.load('assets/$name');
      File('${temp.path}/$name').writeAsBytesSync(data.buffer.asUint8List());
    }
    frames = await _Frames.open(temp);
  });
  tearDownAll(() {
    if (!keep) temp.deleteSync(recursive: true);
  });

  String nextOutput() => '${temp.path}/out_${count++}.mp4';

  CaptureJob start({
    required EditMotion motion,
    GeometryPart? geometry,
    VideoTrim? trim,
    VideoTrim? excerpt,
    RecipeAssetId? below,
    CompressionPreset? preset,
    String? output,
    MediaDimensions size = frame,
  }) => transcoder.compress(
    TranscodeRequest(
      sourcePath: '${temp.path}/pattern.mp4',
      outputPath: output ?? nextOutput(),
      preset: preset,
      excerpt: excerpt,
      edits: PreparationEdits(
        recipe: EditRecipe(
          source: RecipeSource(size),
          geometry: geometry,
          video: trim == null ? null : VideoPart(trim: trim),
        ),
        overlay: below,
        motion: motion,
        directory: temp.path,
      ),
    ),
  );

  // --- Which frame ---

  // Loops whose frames name themselves, one above the other.
  final named = [
    _Named('odd', const Duration(milliseconds: 217), 30, 40),
    _Named('second', const Duration(seconds: 1), 30, 130),
    _Named('slow', const Duration(milliseconds: 1250), 24, 220),
  ];

  EditMotion numbers({MotionPicture? picture}) => EditMotion(
    overlays: [for (final loop in named) loop.overlay],
    picture: picture,
  );

  /// Holds every frame of [output] to the rule, the loops having played
  /// [offset] at its start; gives the times of its frames.
  Future<List<Duration>> expectFrames(
    CaptureOutput output, {
    Duration offset = Duration.zero,
  }) async {
    final times = <Duration>[];
    await frames.each(output, (time, image) async {
      times.add(time);
      final bytes = (await image.toByteData())!;
      final scale = image.width / frame.width;
      for (final loop in named) {
        expect(
          loop.numberIn(bytes, image.width, scale),
          loop.loop.frameAt(time + offset),
          reason: '${loop.name} at $time of ${output.path}',
        );
      }
    });
    return times;
  }

  group('every output frame shows the frame of its time', () {
    setUpAll(() {
      for (final loop in named) {
        File('${temp.path}/${loop.name}.mpxf').writeAsBytesSync(loop.file());
      }
    });

    for (final (name, trim) in [
      ('whole', null),
      ('cut on a frame', (700, 1500)),
      ('cut between two frames', (715, 1500)),
    ]) {
      test(name, () async {
        final output = await start(
          motion: numbers(),
          trim: trim == null
              ? null
              : VideoTrim(
                  Duration(milliseconds: trim.$1),
                  Duration(milliseconds: trim.$2),
                ),
        ).output;
        final times = await expectFrames(output);
        expect(times.first, Duration.zero);
        expect(times.length, trim == null ? 60 : inInclusiveRange(23, 25));
      });
    }

    test('an excerpt, as the whole at that place', () async {
      final output = await start(
        motion: numbers(),
        trim: VideoTrim(
          const Duration(milliseconds: 300),
          const Duration(seconds: 2),
        ),
        excerpt: VideoTrim(
          const Duration(milliseconds: 1000),
          const Duration(milliseconds: 1800),
        ),
      ).output;
      await expectFrames(output, offset: const Duration(milliseconds: 700));
    });

    for (final (name, duration, excerpt, length) in [
      ('a photo', const Duration(milliseconds: 2017), null, 61),
      (
        'an excerpt of a photo',
        const Duration(seconds: 3),
        VideoTrim(
          const Duration(milliseconds: 1100),
          const Duration(milliseconds: 2100),
        ),
        30,
      ),
    ]) {
      test(name, () async {
        final output = await start(
          motion: numbers(
            picture: MotionPicture(
              file: RecipeAssetId('pattern_0.png'),
              size: frame,
              duration: duration,
            ),
          ),
          excerpt: excerpt,
        ).output;
        final times = await expectFrames(
          output,
          offset: excerpt?.start ?? Duration.zero,
        );
        expect(times, hasLength(length));
        for (final (i, time) in times.indexed) {
          expect(time.inMicroseconds, closeTo(i * 1000000 / 30, 600));
        }
      });
    }
  });

  // --- What it looks like ---

  Future<ui.Image> decoded(String name) async {
    final codec = await ui.instantiateImageCodec(
      File('${temp.path}/$name').readAsBytesSync(),
    );
    return (await codec.getNextFrame()).image;
  }

  Future<ui.Image> band(double left, double width, ui.Color colour) {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(
      ui.Rect.fromLTWH(left, 20, width, 300),
      ui.Paint()..color = colour,
    );
    return recorder.endRecording().toImage(frame.width, frame.height);
  }

  Future<RecipeAssetId> save(ui.Image image, String name) async {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('${temp.path}/$name').writeAsBytesSync(data!.buffer.asUint8List());
    return RecipeAssetId(name);
  }

  // Two overlays, one half over the other, turned, one of them mirrored and
  // both reduced; clear and half clear parts in each.
  final flags = [
    MovingOverlay(
      loop: RecipeAssetId('flag.mpxf'),
      period: const Duration(milliseconds: 200),
      frameRate: 10,
      center: SourcePoint(300, 170),
      size: SourceSize(180, 120),
      angle: EditAngle.degrees(27),
    ),
    MovingOverlay(
      loop: RecipeAssetId('flag.mpxf'),
      period: const Duration(milliseconds: 200),
      frameRate: 10,
      center: SourcePoint(350, 210),
      size: SourceSize(150, 100),
      angle: EditAngle.degrees(-50),
      mirrored: true,
    ),
  ];

  /// What the editor shows of [source] with everything over it.
  Future<ui.Image> painted(
    ui.Image source,
    CaptureOutput output, {
    GeometryPart? geometry,
    ui.Image? below,
    ui.Image? above,
    int flagFrame = 0,
  }) async {
    final part = geometry ?? GeometryPart.full(frame);
    final (width, height) = part.quarterTurns.isOdd
        ? (part.size.height, part.size.width)
        : (part.size.width, part.size.height);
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
    if (below != null) canvas.drawImage(below, ui.Offset.zero, paint);
    final flag = await _Flag.image(flagFrame);
    for (final overlay in flags) {
      canvas
        ..save()
        ..translate(overlay.center.x, overlay.center.y)
        ..rotate(overlay.angle.radians)
        ..scale(overlay.mirrored ? -1 : 1, 1)
        ..drawImageRect(
          flag,
          ui.Offset.zero &
              ui.Size(flag.width.toDouble(), flag.height.toDouble()),
          ui.Rect.fromCenter(
            center: ui.Offset.zero,
            width: overlay.size.width,
            height: overlay.size.height,
          ),
          paint,
        )
        ..restore();
    }
    if (above != null) canvas.drawImage(above, ui.Offset.zero, paint);
    return recorder.endRecording().toImage(
      output.dimensions.width,
      output.dimensions.height,
    );
  }

  Future<void> expectShows(
    CaptureOutput output,
    ui.Image expected, {
    Duration at = Duration.zero,
  }) async {
    final actual = await frames.at(output, at);
    expect((actual.width, actual.height), (expected.width, expected.height));
    final (width, height) = (actual.width, actual.height);
    final a = (await expected.toByteData())!;
    final b = (await actual.toByteData())!;
    var best = (double.infinity, 0, 0);
    for (var dy = -2; dy <= 2; dy++) {
      for (var dx = -2; dx <= 2; dx++) {
        var sum = 0;
        for (var y = 3; y < height - 3; y++) {
          for (var x = 3; x < width - 3; x++) {
            for (var c = 0; c < 3; c++) {
              sum +=
                  (a.getUint8((y * width + x) * 4 + c) -
                          b.getUint8(((y + dy) * width + x + dx) * 4 + c))
                      .abs();
            }
          }
        }
        final mean = sum / ((width - 6) * (height - 6) * 3);
        if (mean < best.$1) best = (mean, dx, dy);
      }
    }
    debugPrint(
      'MOVING ${output.path.split('/').last} ${output.dimensions} at $at '
      'mean ${best.$1.toStringAsFixed(2)} at ${best.$2}, ${best.$3}',
    );
    if (keep) {
      await save(expected, '${output.path.split('/').last}_expected.png');
      await save(actual, '${output.path.split('/').last}_actual.png');
    }
    expect((best.$2, best.$3), (0, 0));
    expect(best.$1, lessThan(6));
  }

  group('it looks as the editor drew it', () {
    late ui.Image below;
    late ui.Image above;
    setUpAll(() async {
      File('${temp.path}/flag.mpxf').writeAsBytesSync(_Flag.file());
      below = await band(180, 200, const ui.Color(0x80FF2D55));
      above = await band(300, 40, const ui.Color(0xFF00C853));
    });

    final all = GeometryPart(
      center: SourcePoint(310, 180),
      size: SourceSize(460, 230),
      angle: EditAngle.degrees(-9),
      mirrored: true,
      quarterTurns: 1,
    );
    for (final (name, geometry, preset) in [
      ('over the whole frame', null, null),
      ('cut, tilted, mirrored and turned', all, null),
      ('and scaled down', all, CompressionPreset.tiny),
    ]) {
      test('a video, $name', () async {
        final output = await start(
          motion: EditMotion(
            overlays: flags,
            above: await save(above, 'above.png'),
          ),
          geometry: geometry,
          preset: preset,
          below: await save(below, 'below.png'),
        ).output;
        await expectShows(
          output,
          await painted(
            await decoded('pattern_0.png'),
            output,
            geometry: geometry,
            below: below,
            above: above,
          ),
        );
        // The second frame of the loop, in its fourth round.
        await expectShows(
          output,
          await painted(
            await decoded('pattern_21.png'),
            output,
            geometry: geometry,
            below: below,
            above: above,
            flagFrame: 1,
          ),
          at: const Duration(milliseconds: 702),
        );
      });

      test('a photo, $name', () async {
        // Written anew, as an editor does: the file has a video's profile,
        // which a photo is converted from.
        final photo = await decoded('pattern_0.png');
        final file = await save(photo, 'photo.png');
        final output = await start(
          motion: EditMotion(
            overlays: flags,
            above: await save(above, 'above.png'),
            picture: MotionPicture(
              file: file,
              size: frame,
              duration: const Duration(seconds: 1),
            ),
          ),
          geometry: geometry,
          preset: preset,
        ).output;
        final probed = await transcoder.probe(output.path);
        expect(probed.dimensions, output.dimensions);
        expect(probed.hasAudio, isFalse);
        expect(probed.codec, SourceCodec.h264);
        expect(probed.duration.inMilliseconds, closeTo(1000, 34));
        for (final (at, flagFrame) in [(0, 0), (510, 1)]) {
          await expectShows(
            output,
            await painted(
              photo,
              output,
              geometry: geometry,
              above: above,
              flagFrame: flagFrame,
            ),
            at: Duration(milliseconds: at),
          );
        }
      });
    }
  });

  test('a photo is prepared as a video, by one call', () async {
    File('${temp.path}/flag.mpxf').writeAsBytesSync(_Flag.file());
    final preparer = MediaPreparer(
      codec: const PlatformPreparationCodec(),
      transcoder: transcoder,
      outputDirectory: '${temp.path}/prepared',
    );
    final prepared = await preparer
        .prepare(
          PreparationInput(
            '${temp.path}/pattern_0.png',
            edits: PreparationEdits(
              recipe: EditRecipe(source: const RecipeSource(frame)),
              motion: EditMotion(
                overlays: flags,
                picture: MotionPicture(
                  file: RecipeAssetId('pattern_0.png'),
                  size: frame,
                  duration: const Duration(milliseconds: 600),
                ),
              ),
              directory: temp.path,
            ),
          ),
          const PreparationIntent.photo(),
          PreparationPolicy.$IOS,
        )
        .result;
    expect(prepared.kind, PreparedKind.video);
    expect(prepared.animated, isTrue);
    expect(prepared.thumbnail, isNotNull);
    expect(File(prepared.path).existsSync(), isTrue);
  });

  // --- What goes wrong ---

  final picture = MotionPicture(
    file: RecipeAssetId('pattern_0.png'),
    size: frame,
    duration: const Duration(seconds: 1),
  );

  group('a file that is', () {
    setUpAll(() {
      for (final MapEntry(key: name, value: bytes)
          in FrameLoopSample.damaged().entries) {
        File('${temp.path}/$name').writeAsBytesSync(bytes);
      }
    });

    for (final (file, code) in [
      ('gone.mpxf', PreparationFailed.missingFile),
      for (final name in FrameLoopSample.damaged().keys)
        (name, PreparationFailed.damagedFile),
    ]) {
      for (final still in [null, picture]) {
        test(
          '$file fails as $code, ${still == null ? 'video' : 'photo'}',
          () async {
            final path = nextOutput();
            final job = start(
              motion: EditMotion(
                overlays: [
                  MovingOverlay(
                    loop: RecipeAssetId(file),
                    period: const Duration(seconds: 1),
                    frameRate: 10,
                    center: SourcePoint(100, 100),
                    size: SourceSize(100, 100),
                  ),
                ],
                picture: still,
              ),
              output: path,
            );
            await expectLater(
              job.output,
              throwsA(
                isA<CaptureFailed>().having(
                  (error) => error.code,
                  'code',
                  code,
                ),
              ),
            );
            expect(File(path).existsSync(), isFalse);
          },
        );
      }
    }
  });

  for (final still in [null, picture]) {
    for (final wait in [Duration.zero, const Duration(milliseconds: 60)]) {
      test('a cancel after ${wait.inMilliseconds} ms leaves no file, and the '
          'next export runs, ${still == null ? 'video' : 'photo'}', () async {
        File('${temp.path}/flag.mpxf').writeAsBytesSync(_Flag.file());
        final path = nextOutput();
        final motion = EditMotion(
          overlays: flags,
          picture: still == null
              ? null
              : MotionPicture(
                  file: still.file,
                  size: frame,
                  duration: const Duration(seconds: 60),
                ),
        );
        final job = start(motion: motion, output: path);
        final ended = expectLater(job.output, throwsA(isA<CaptureCancelled>()));
        await Future<void>.delayed(wait);
        await job.cancel();
        await ended;
        // It takes the minute's place at once, not when that is drawn.
        final watch = Stopwatch()..start();
        await start(
          motion: EditMotion(overlays: flags, picture: still),
        ).output;
        debugPrint('MOVING after a cancel: ${watch.elapsedMilliseconds} ms');
        expect(File(path).existsSync(), isFalse);
      });
    }
  }

  // Three stickers of 512 over a minute: a loop held whole would be 270 MB.
  test('memory stays flat over a long clip', () async {
    final loops = <MovingOverlay>[];
    for (var i = 0; i < 3; i++) {
      final name = 'large_$i.mpxf';
      File('${temp.path}/$name').writeAsBytesSync(_Large.file(i));
      loops.add(
        MovingOverlay(
          loop: RecipeAssetId(name),
          period: const Duration(seconds: 3),
          frameRate: 30,
          center: SourcePoint(120.0 + 200 * i, 180),
          size: SourceSize(180, 180),
          angle: EditAngle.degrees(10.0 * i),
        ),
      );
    }
    final watch = Stopwatch()..start();
    final job = start(
      motion: EditMotion(
        overlays: loops,
        picture: MotionPicture(
          file: RecipeAssetId('pattern_0.png'),
          size: frame,
          duration: const Duration(minutes: 1),
        ),
      ),
    );
    final used = <(double, int)>[];
    job.progress.listen(
      (progress) => used.add((progress.fraction, ProcessInfo.currentRss)),
    );
    await job.output;
    int most(double from, double to) => [
      for (final (at, bytes) in used)
        if (at >= from && at < to) bytes ~/ (1 << 20),
    ].fold(0, math.max);
    debugPrint(
      'MOVING minute in ${watch.elapsedMilliseconds} ms, MB: '
      '${most(0, 0.3)}, ${most(0.3, 0.6)}, ${most(0.6, 1)}',
    );
    expect(used.length, greaterThan(10), reason: 'told as it goes');
    expect(most(0.3, 1) - most(0, 0.3), lessThan(40));
  });

  test('what it costs beside an export with nothing moving', () async {
    File('${temp.path}/flag.mpxf').writeAsBytesSync(_Flag.file());
    Future<int> time(CaptureJob Function() begin) async {
      final times = <int>[];
      for (var i = 0; i < 5; i++) {
        final watch = Stopwatch()..start();
        await begin().output;
        times.add(watch.elapsedMilliseconds);
      }
      return (times..sort())[2];
    }

    final still = await time(
      () => transcoder.compress(
        TranscodeRequest(
          sourcePath: '${temp.path}/pattern.mp4',
          outputPath: nextOutput(),
          preset: null,
          edits: PreparationEdits(
            recipe: EditRecipe(
              source: const RecipeSource(frame),
              geometry: GeometryPart.full(frame).copyWith(mirrored: true),
            ),
            directory: temp.path,
          ),
        ),
      ),
    );
    final moving = await time(
      () => start(
        motion: EditMotion(overlays: flags),
        geometry: GeometryPart.full(frame).copyWith(mirrored: true),
      ),
    );
    debugPrint('MOVING 2 s of video: $still ms, with two loops $moving ms');
  });
}

/// The frames of exported files, decoded by the platform's player.
final class _Frames {
  _Frames._(this._backend, this._paths);

  final NativePlayerBackend _backend;
  final Map<MediaKey, String> _paths;

  static Future<_Frames> open(Directory directory) async {
    final paths = <MediaKey, String>{};
    final store = await BytesCache.open(directory: '${directory.path}/cache');
    return _Frames._(
      NativePlayerBackend(
        readers: NativeRangedReaders(
          RangedBytes(store: store, client: HttpBytesClient()),
        ),
        sourcesOf: (key) => [PlayerSource.local(Uri.file(paths[key]!))],
      ),
      paths,
    );
  }

  PlayerFrameReader _reader(CaptureOutput output) {
    final key = MediaKey.remote(output.path.split('/').last);
    _paths[key] = output.path;
    return _backend.openFrames(key);
  }

  /// The frame shown at [time].
  Future<ui.Image> at(CaptureOutput output, Duration time) async {
    final reader = _reader(output);
    try {
      return (await reader.frameAt(time))!.image;
    } finally {
      reader.release();
    }
  }

  /// Hands over every frame with its own time, in order.
  Future<void> each(
    CaptureOutput output,
    Future<void> Function(Duration time, ui.Image image) visit,
  ) async {
    final reader = _reader(output);
    try {
      Duration? last;
      for (
        var at = Duration.zero;
        at < output.duration;
        at += const Duration(milliseconds: 8)
      ) {
        final frame = (await reader.frameAt(at))!;
        if (frame.time != last) await visit(frame.time, frame.image);
        last = frame.time;
        frame.dispose();
      }
    } finally {
      reader.release();
    }
  }
}

/// A loop whose frames name themselves: eight fields of white and black, the
/// first white, the second black, five bits of the number from the lowest, and
/// their parity.
final class _Named {
  _Named(this.name, Duration period, int frameRate, this.top)
    : loop = FrameLoop(
        size: const MediaDimensions(_fields * _side, _side),
        period: period,
        frameRate: frameRate,
      );

  static const _fields = 8;
  static const _side = 20;
  static const _left = 60.0;

  final String name;
  final FrameLoop loop;
  final double top;

  MovingOverlay get overlay => MovingOverlay(
    loop: RecipeAssetId('$name.mpxf'),
    period: loop.period,
    frameRate: loop.frameRate,
    center: SourcePoint(_left + _fields * _side, top + _side),
    size: SourceSize(_fields * _side * 2, _side * 2),
  );

  static bool _isWhite(int field, int number) => switch (field) {
    0 => true,
    1 => false,
    < 7 => number >> (field - 2) & 1 == 1,
    _ => [
      for (var bit = 0; bit < 5; bit++) number >> bit & 1,
    ].reduce((a, b) => a ^ b).isOdd,
  };

  Uint8List file() => _pack(loop, (number) {
    final pixels = Uint8List(loop.bytesPerFrame);
    for (var i = 0; i < _fields * _side * _side; i++) {
      final value = _isWhite(i ~/ _side % _fields, number) ? 255 : 0;
      pixels
        ..fillRange(i * 4, i * 4 + 3, value)
        ..[i * 4 + 3] = 255;
    }
    return pixels;
  });

  /// The number read off an output whose pixels are [scale] of the source's.
  int numberIn(ByteData bytes, int width, double scale) {
    final fields = [
      for (var field = 0; field < _fields; field++)
        bytes.getUint8(
              ((top + _side) * scale).round() * width * 4 +
                  ((_left + (field * 2 + 1) * _side) * scale).round() * 4 +
                  1,
            ) >
            127,
    ];
    var number = 0;
    for (var bit = 0; bit < 5; bit++) {
      if (fields[bit + 2]) number |= 1 << bit;
    }
    for (final (field, isWhite) in fields.indexed) {
      if (_isWhite(field, number) != isWhite) {
        fail('$name is not legible: $fields');
      }
    }
    return number;
  }
}

/// Two frames with a colour of its own in every corner, a clear part and a
/// half clear one.
abstract final class _Flag {
  static final FrameLoop _loop = FrameLoop(
    size: const MediaDimensions(288, 192),
    period: const Duration(milliseconds: 200),
    frameRate: 10,
  );

  static Uint8List _pixels(int number) {
    final MediaDimensions(:width, :height) = _loop.size;
    final pixels = Uint8List(_loop.bytesPerFrame);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final (u, v) = (x / (width - 1), y / (height - 1));
        final middle = v > 0.35 && v < 0.65;
        final alpha = middle && u < 0.33 ? 0 : (middle && u > 0.66 ? 128 : 255);
        final colours = [255 * u, 255 * v, 255 * (1 - u) * (1 - v)];
        final at = (y * width + x) * 4;
        for (var c = 0; c < 3; c++) {
          pixels[at + c] = (colours[(c + number) % 3] * alpha / 255).round();
        }
        pixels[at + 3] = alpha;
      }
    }
    return pixels;
  }

  static Uint8List file() => _pack(_loop, _pixels);

  static Future<ui.Image> image(int number) {
    final made = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      _pixels(number),
      _loop.size.width,
      _loop.size.height,
      ui.PixelFormat.rgba8888,
      made.complete,
    );
    return made.future;
  }
}

/// Three seconds of 512 x 512.
abstract final class _Large {
  static Uint8List file(int seed) {
    final loop = FrameLoop(
      size: const MediaDimensions(512, 512),
      period: const Duration(seconds: 3),
      frameRate: 30,
    );
    return _pack(loop, (number) {
      final pixels = Uint8List(loop.bytesPerFrame);
      final words = Uint32List.sublistView(pixels);
      for (var i = 0; i < words.length; i++) {
        final value = (i ~/ 512 + number * 5 + seed * 80) % 256;
        words[i] = 0xFF000000 | value << 16 | 40 << 8 | i % 512 ~/ 2;
      }
      return pixels;
    });
  }
}

Uint8List _pack(FrameLoop loop, Uint8List Function(int number) pixelsOf) {
  final packer = FrameLoopPacker(loop);
  final frames = BytesBuilder();
  for (var i = 0; i < loop.length; i++) {
    frames.add(packer.add(pixelsOf(i)));
  }
  return (BytesBuilder()
        ..add(packer.head())
        ..add(frames.takeBytes()))
      .takeBytes();
}
