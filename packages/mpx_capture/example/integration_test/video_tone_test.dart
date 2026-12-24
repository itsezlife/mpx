import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

/// The colour changes of an exported video, on a real device, held to their
/// formulas in Dart over the whole upright frame.
///
/// `tones.mp4` is 320 x 180, 3 s at 25 frames a second, H.264 Main in BT.709:
/// hue over the width, lightness over the height, greys on the right, nothing
/// an encoder has trouble with. `tones_turned.mp4` is the same samples with a
/// quarter turn on the track, `tones_0.png` the first frame, `tones_hlg.mp4`
/// 2 s of the like in HLG. The app must stay
/// in front: in the background Flutter draws nothing.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const transcoder = PlatformTranscoder();
  const size = MediaDimensions(320, 180);
  final applies = Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

  late Directory temp;
  late PixelImage source;
  var outputs = 0;

  Future<String> asset(String name) async {
    final file = File('${temp.path}/$name');
    if (!file.existsSync()) {
      final data = await rootBundle.load('assets/$name');
      file.writeAsBytesSync(data.buffer.asUint8List());
    }
    return file.path;
  }

  Future<ui.Image> decoded(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    return (await codec.getNextFrame()).image;
  }

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('mpx_video_tone_');
    source = await PixelImage.read(
      await decoded(File(await asset('tones_0.png')).readAsBytesSync()),
    );
  });
  tearDownAll(() => temp.deleteSync(recursive: true));

  Future<String> exportFile(
    String path, {
    MediaDimensions of = size,
    AdjustPart? adjust,
    GeometryPart? geometry,
    ui.Image? overlay,
    VideoPart? video,
  }) async {
    RecipeAssetId? overlayId;
    if (overlay != null) {
      overlayId = RecipeAssetId('overlay_$outputs.png');
      final png = await overlay.toByteData(format: ui.ImageByteFormat.png);
      File(
        '${temp.path}/${overlayId.value}',
      ).writeAsBytesSync(png!.buffer.asUint8List());
    }
    final output = await transcoder
        .compress(
          TranscodeRequest(
            sourcePath: path,
            outputPath: '${temp.path}/out_${outputs++}.mp4',
            preset: null,
            edits: PreparationEdits(
              recipe: EditRecipe(
                source: RecipeSource(of),
                adjust: adjust,
                geometry: geometry,
                video: video,
              ),
              overlay: overlayId,
              directory: temp.path,
            ),
          ),
        )
        .output;
    expect(output.reencoded, isTrue);
    return output.path;
  }

  Future<String> export(
    String name, {
    MediaDimensions of = size,
    AdjustPart? adjust,
    GeometryPart? geometry,
    ui.Image? overlay,
    VideoPart? video,
  }) async => exportFile(
    await asset(name),
    of: of,
    adjust: adjust,
    geometry: geometry,
    overlay: overlay,
    video: video,
  );

  // A JPEG without its colour profile (its APP2 segments): a video's still
  // names BT.709, and decoding by that would change the stored values.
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

  Future<PixelImage> firstFrame(String path) async {
    final still = await const PlatformPreparationCodec().videoThumbnail(
      path,
      const ThumbnailSpec(side: 4096, quality: 100),
    );
    return PixelImage.read(await decoded(withoutProfile(still.bytes!)));
  }

  void expectIs(PixelImage actual, PixelImage expected, String reason) {
    final difference = VideoToneParity.difference(actual, expected);
    debugPrint('VIDEO_TONE $reason: ${difference.toStringAsFixed(2)}');
    expect(
      difference,
      lessThanOrEqualTo(VideoToneParity.tolerance),
      reason: reason,
    );
  }

  Future<ui.Image> imageOf(PixelImage pixels) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(pixels.rgba);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: pixels.size.width,
      height: pixels.size.height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await descriptor.instantiateCodec();
    return (await codec.getNextFrame()).image;
  }

  // [source] turned a quarter, as the turned clip shows it.
  Future<PixelImage> turned() async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..translate(180, 0)
      ..rotate(math.pi / 2)
      ..drawImage(await imageOf(source), ui.Offset.zero, ui.Paint());
    return PixelImage.read(await recorder.endRecording().toImage(180, 320));
  }

  test('encoding alone costs less than the bound', () async {
    if (!applies) return markTestSkipped('no colour changes here');
    final path = await export(
      'tones.mp4',
      // Encoded, and the first frame is the source's.
      geometry: GeometryPart(
        center: SourcePoint(160, 90),
        size: SourceSize(320, 178),
      ),
    );
    final frame = await firstFrame(path);
    final cut = PixelImage(
      size: const MediaDimensions(320, 178),
      rgba: source.rgba.sublist(320 * 4, 320 * 179 * 4),
    );
    expectIs(frame, cut, 'the floor');
  });

  for (final MapEntry(key: name, value: adjust)
      in VideoToneParity.cases.entries) {
    test('is the formula: $name', () async {
      if (!applies) return markTestSkipped('no colour changes here');
      final frame = await firstFrame(await export('tones.mp4', adjust: adjust));
      final expected = VideoToneParity.expected(source, adjust);
      expectIs(frame, expected, name);
      final missing = VideoToneParity.missing(
        frame,
        frame: source,
        expected: expected,
      );
      debugPrint('VIDEO_TONE   missing ${missing.toStringAsFixed(2)}');
      expect(missing, lessThan(0.9), reason: '$name is drawn at all');
    });
  }

  test('a turned video is changed upright, its vignette too', () async {
    if (!applies) return markTestSkipped('no colour changes here');
    final upright = await turned();
    for (final name in ['vignette 1.0', 'all together']) {
      final adjust = VideoToneParity.cases[name]!;
      final path = await export(
        'tones_turned.mp4',
        of: upright.size,
        adjust: adjust,
      );
      expectIs(
        await firstFrame(path),
        VideoToneParity.expected(upright, adjust),
        'turned, $name',
      );
    }
  });

  // What the editor shows: the changed frame, the overlay over it with its own
  // colours, then the geometry. Another order puts the overlay's colours or
  // the vignette's middle somewhere else.
  test('the colours change first, then comes the overlay, then the '
      'geometry', () async {
    if (!applies) return markTestSkipped('no colour changes here');
    final adjust = AdjustPart(
      values: const {AdjustTool.vignette: 1, AdjustTool.exposure: 0.6},
    );
    final geometry = GeometryPart(
      center: SourcePoint(100, 100),
      size: SourceSize(180, 120),
      mirrored: true,
      quarterTurns: 1,
    );
    final overlayRecorder = ui.PictureRecorder();
    ui.Canvas(overlayRecorder)
      ..drawRect(
        const ui.Rect.fromLTWH(30, 50, 50, 40),
        ui.Paint()..color = const ui.Color(0xFF406080),
      )
      ..drawRect(
        const ui.Rect.fromLTWH(100, 90, 60, 50),
        ui.Paint()..color = const ui.Color(0x80C04040),
      );
    final overlay = await overlayRecorder.endRecording().toImage(320, 180);

    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..translate(60, 90)
      ..rotate(math.pi / 2)
      ..scale(-1, 1)
      ..translate(-100, -100)
      ..drawImage(
        await imageOf(VideoToneParity.expected(source, adjust)),
        ui.Offset.zero,
        ui.Paint(),
      )
      ..drawImage(overlay, ui.Offset.zero, ui.Paint());
    final expected = await PixelImage.read(
      await recorder.endRecording().toImage(120, 180),
    );

    final path = await export(
      'tones.mp4',
      adjust: adjust,
      geometry: geometry,
      overlay: overlay,
    );
    expectIs(await firstFrame(path), expected, 'adjust, overlay, geometry');
  });

  test('every frame is changed, the first of a trim as well', () async {
    if (!applies) return markTestSkipped('no colour changes here');
    final trim = VideoPart(
      trim: VideoTrim(
        const Duration(milliseconds: 1600),
        const Duration(milliseconds: 2400),
      ),
    );
    final adjust = VideoToneParity.cases['all together']!;
    final plain = await firstFrame(await export('tones.mp4', video: trim));
    final path = await export('tones.mp4', video: trim, adjust: adjust);
    expectIs(
      await firstFrame(path),
      VideoToneParity.expected(plain, adjust),
      'trimmed',
    );
  });

  // Held to the same video sent without colour changes: how it is brought to
  // SDR is the platform's.
  test('an HDR video is changed after it is brought to SDR', () async {
    if (!applies) return markTestSkipped('no colour changes here');
    // Encoded for its trim alone.
    final trim = VideoPart(
      trim: VideoTrim(
        const Duration(milliseconds: 500),
        const Duration(milliseconds: 1500),
      ),
    );
    final plain = await firstFrame(await export('tones_hlg.mp4', video: trim));
    for (final name in ['exposure -0.6', 'all together']) {
      final adjust = VideoToneParity.cases[name]!;
      final path = await export('tones_hlg.mp4', video: trim, adjust: adjust);
      expect((await transcoder.probe(path)).codec, SourceCodec.h264);
      expectIs(
        await firstFrame(path),
        VideoToneParity.expected(plain, adjust),
        'hdr, $name',
      );
    }
  });

  // A platform may bring the first frame to SDR in another way than the rest:
  // a flash. The same moment as a first frame and as a later one.
  test('the first frame of an HDR video is as the others', () async {
    if (!applies) return markTestSkipped('no colour changes here');
    VideoPart from(int milliseconds) => VideoPart(
      trim: VideoTrim(
        Duration(milliseconds: milliseconds),
        Duration(milliseconds: milliseconds + 1000),
      ),
    );
    final first = await firstFrame(
      await export('tones_hlg.mp4', video: from(600)),
    );
    final whole = await export('tones_hlg.mp4', video: from(200));
    final later = await firstFrame(
      await exportFile(
        whole,
        video: VideoPart(
          trim: VideoTrim(
            const Duration(milliseconds: 400),
            const Duration(milliseconds: 900),
          ),
        ),
      ),
    );
    expectIs(first, later, 'hdr, the first frame');
  });
}
