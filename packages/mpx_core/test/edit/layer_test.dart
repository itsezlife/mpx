import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

import '../support/gles.dart';
import '../support/swift_checks.dart';

const _source = MediaDimensions(320, 180);

/// A box over the source: its middle, its size, its turn, whether mirrored.
typedef _Box = ({Offset center, Size size, double degrees, bool mirrored});

/// How the source is cut and how large the output is.
typedef _Cut = ({GeometryPart geometry, MediaDimensions output});

final _full = GeometryPart.full(_source);

final Map<String, (_Cut, _Box)> _cases = {
  'as it is': (
    (geometry: _full, output: _source),
    (
      center: const Offset(160, 90),
      size: const Size(96, 64),
      degrees: 0,
      mirrored: false,
    ),
  ),
  'between pixels and turned': (
    (geometry: _full, output: _source),
    (
      center: const Offset(130.4, 88.7),
      size: const Size(120, 80),
      degrees: 27,
      mirrored: false,
    ),
  ),
  'mirrored then turned': (
    (geometry: _full, output: _source),
    (
      center: const Offset(170, 95),
      size: const Size(110, 74),
      degrees: -40,
      mirrored: true,
    ),
  ),
  'made much smaller': (
    (geometry: _full, output: _source),
    (
      center: const Offset(100, 60),
      size: const Size(27, 18),
      degrees: 12,
      mirrored: false,
    ),
  ),
  'past the edge': (
    (geometry: _full, output: _source),
    (
      center: const Offset(6, 170),
      size: const Size(150, 100),
      degrees: 100,
      mirrored: false,
    ),
  ),
  'stretched': (
    (geometry: _full, output: _source),
    (
      center: const Offset(200, 90),
      size: const Size(60, 150),
      degrees: 8,
      mirrored: false,
    ),
  ),
  'on a source with every change': (
    (
      geometry: GeometryPart(
        center: SourcePoint(150, 90),
        size: SourceSize(230, 116),
        angle: EditAngle.degrees(-9),
        mirrored: true,
        quarterTurns: 1,
      ),
      output: const MediaDimensions(174, 346),
    ),
    (
      center: const Offset(140, 80),
      size: const Size(90, 60),
      degrees: 33,
      mirrored: true,
    ),
  ),
  'on a source scaled down': (
    (
      geometry: _full.copyWith(quarterTurns: 3),
      output: const MediaDimensions(90, 160),
    ),
    (
      center: const Offset(160, 90),
      size: const Size(150, 100),
      degrees: -20,
      mirrored: false,
    ),
  ),
};

/// What an editor's canvas is given: source to output.
Matrix4 _toOutput(_Cut cut) {
  final part = cut.geometry;
  final (width, height) = part.quarterTurns.isOdd
      ? (part.size.height, part.size.width)
      : (part.size.width, part.size.height);
  return Matrix4.identity()
    ..scaleByDouble(cut.output.width / width, cut.output.height / height, 1, 1)
    ..translateByDouble(width / 2, height / 2, 0, 1)
    ..rotateZ(part.quarterTurns * math.pi / 2)
    ..scaleByDouble(part.mirrored ? -1 : 1, 1, 1, 1)
    ..rotateZ(part.angle.radians)
    ..translateByDouble(-part.center.x, -part.center.y, 0, 1);
}

/// The unit square of a picture onto the source.
Matrix4 _toSource(_Box box) => Matrix4.identity()
  ..translateByDouble(box.center.dx, box.center.dy, 0, 1)
  ..rotateZ(box.degrees * math.pi / 180)
  ..scaleByDouble(
    box.mirrored ? -box.size.width : box.size.width,
    box.size.height,
    1,
    1,
  )
  ..translateByDouble(-0.5, -0.5, 0, 1);

/// The numbers of a picture of [pixels] under [unit], the unit square onto the
/// output, for the program Android runs.
GlesLayer _layer(PixelImage picture, Matrix4 unit, MediaDimensions output) {
  final MediaDimensions(:width, :height) = output;
  Offset land(double u, double v) =>
      MatrixUtils.transformPoint(unit, Offset(u, v));
  final origin = land(0, 0);
  final right = land(1, 0) - origin;
  final down = land(0, 1) - origin;
  final area = right.dx * down.dy - right.dy * down.dx;
  final (x, y) = (1 / right.distance, 1 / down.distance);
  return GlesLayer(
    picture: picture,
    corners: [
      for (final v in [-y, 1 + y])
        for (final u in [-x, 1 + x]) ...[
          land(u, v).dx / width * 2 - 1,
          1 - land(u, v).dy / height * 2,
          u,
          v,
        ],
    ],
    width: right.distance,
    height: down.distance,
    step: [down.dy / area, -right.dy / area, -down.dx / area, right.dx / area],
    taps: math
        .max(
          picture.size.width / right.distance,
          picture.size.height / down.distance,
        )
        .clamp(1, 16)
        .ceilToDouble(),
  );
}

String _row(String name, _Cut cut, _Box box, GlesLayer layer) => [
  name,
  _source.width,
  _source.height,
  cut.geometry.center.x,
  cut.geometry.center.y,
  cut.geometry.size.width,
  cut.geometry.size.height,
  cut.geometry.angle.degrees,
  cut.geometry.quarterTurns,
  cut.geometry.mirrored,
  cut.output.width,
  cut.output.height,
  box.center.dx,
  box.center.dy,
  box.size.width,
  box.size.height,
  box.degrees,
  box.mirrored,
  layer.picture.size.width,
  layer.picture.size.height,
  for (final value in [
    layer.width,
    layer.height,
    ...layer.step,
    ...layer.corners,
  ])
    value.toStringAsFixed(4),
  layer.taps.toInt(),
].join(',');

/// Premultiplied. Every corner another colour, so a wrong turn or mirror
/// shows; clear at the left third of its middle and half clear at the right.
PixelImage _flag(MediaDimensions size, {int turn = 0}) {
  final rgba = Uint8List(size.width * size.height * 4);
  for (var y = 0; y < size.height; y++) {
    for (var x = 0; x < size.width; x++) {
      final (u, v) = (x / (size.width - 1), y / (size.height - 1));
      final middle = v > 0.35 && v < 0.65;
      final alpha = middle && u < 0.33 ? 0 : (middle && u > 0.66 ? 128 : 255);
      final colours = [255 * u, 255 * v, 255 * (1 - u) * (1 - v)];
      for (var c = 0; c < 3; c++) {
        rgba[(y * size.width + x) * 4 + c] =
            (colours[(c + turn) % 3] * alpha / 255).round();
      }
      rgba[(y * size.width + x) * 4 + 3] = alpha;
    }
  }
  return PixelImage(size: size, rgba: rgba);
}

/// Opaque and smooth, of the source's size.
PixelImage _photo() {
  final rgba = Uint8List(_source.width * _source.height * 4);
  for (var y = 0; y < _source.height; y++) {
    for (var x = 0; x < _source.width; x++) {
      rgba.setAll((y * _source.width + x) * 4, [
        60 + 120 * x ~/ _source.width,
        200 - 120 * y ~/ _source.height,
        90,
        255,
      ]);
    }
  }
  return PixelImage(size: _source, rgba: rgba);
}

Future<ui.Image> _image(PixelImage pixels) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(pixels.rgba);
  final codec = await ui.ImageDescriptor.raw(
    buffer,
    width: pixels.size.width,
    height: pixels.size.height,
    pixelFormat: ui.PixelFormat.rgba8888,
  ).instantiateCodec();
  return (await codec.getNextFrame()).image;
}

/// [layers] drawn by Flutter over a black [output], each a picture and the
/// unit square's way onto the output.
Future<PixelImage> _painted(
  MediaDimensions output,
  List<(PixelImage, Matrix4)> layers,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  for (final (pixels, unit) in layers) {
    final image = await _image(pixels);
    canvas
      ..save()
      ..transform(unit.storage)
      ..scale(1 / image.width, 1 / image.height)
      ..drawImage(
        image,
        Offset.zero,
        Paint()..filterQuality = FilterQuality.medium,
      )
      ..restore();
  }
  final drawn = await recorder.endRecording().toImage(
    output.width,
    output.height,
  );
  final bytes = await drawn.toByteData();
  return PixelImage(size: output, rgba: bytes!.buffer.asUint8List());
}

/// Holds [drawn] to [expected]: alike on the whole, and nowhere far off but on
/// edges, which two rasterizers smooth in their own ways.
void _expectAlike(PixelImage drawn, PixelImage expected) {
  expect(drawn.size, expected.size);
  var sum = 0;
  var far = 0;
  final pixels = drawn.size.width * drawn.size.height;
  for (var i = 0; i < drawn.rgba.length; i += 4) {
    var most = 0;
    for (var c = 0; c < 3; c++) {
      final off = (drawn.rgba[i + c] - expected.rgba[i + c]).abs();
      sum += off;
      most = math.max(most, off);
    }
    if (most > 12) far++;
  }
  expect(sum / pixels / 3, lessThan(1), reason: 'mean difference');
  expect(far / pixels, lessThan(0.02), reason: 'part of the pixels far off');
}

/// The picture as a PNG with straight alpha, as an editor writes one.
Future<void> _write(File file, PixelImage pixels) async {
  final image = await _image(pixels);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  file.writeAsBytesSync(png!.buffer.asUint8List());
}

/// Two frames, [first] and then [second], ten a second.
void _writeLoop(File file, PixelImage first, PixelImage second) {
  final packer = FrameLoopPacker(
    FrameLoop(
      size: first.size,
      period: const Duration(milliseconds: 200),
      frameRate: 10,
    ),
  );
  final frames = [
    for (final frame in [first, second])
      Uint8List.fromList(packer.add(frame.rgba)),
  ];
  file.writeAsBytesSync([...packer.head(), ...frames[0], ...frames[1]]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const flagSize = MediaDimensions(144, 96);
  final flag = _flag(flagSize);
  final other = _flag(flagSize, turn: 1);
  // Clear but for a band, and of a size of its own: it is stretched over the
  // source.
  PixelImage band(double from, double to, List<int> colour) {
    const size = MediaDimensions(160, 90);
    final rgba = Uint8List(size.width * size.height * 4);
    for (var y = 0; y < size.height; y++) {
      for (var x = 0; x < size.width; x++) {
        if (x < from * size.width || x >= to * size.width) continue;
        rgba.setAll((y * size.width + x) * 4, colour);
      }
    }
    return PixelImage(size: size, rgba: rgba);
  }

  final below = band(0.3, 0.6, [128, 0, 0, 128]);
  final above = band(0.45, 0.55, [0, 0, 200, 255]);
  final whole = Matrix4.diagonal3Values(
    _source.width.toDouble(),
    _source.height.toDouble(),
    1,
  );

  test('the table of the native tests is what a canvas is given', () {
    expect(File('test/edit/layer_cases.csv').readAsLinesSync(), [
      'name,sourceWidth,sourceHeight,centerX,centerY,width,height,angle,'
          'quarterTurns,mirrored,outputWidth,outputHeight,boxX,boxY,boxWidth,'
          'boxHeight,boxAngle,boxMirrored,pictureWidth,pictureHeight,'
          'drawnWidth,drawnHeight,step1,step2,step3,step4,'
          '${[for (var i = 1; i <= 16; i++) 'corner$i'].join(',')},taps',
      for (final MapEntry(key: name, value: (cut, box)) in _cases.entries)
        _row(
          name,
          cut,
          box,
          _layer(flag, _toOutput(cut) * _toSource(box) as Matrix4, cut.output),
        ),
    ]);
  });

  for (final version in [2, 3]) {
    final found = Gles.open(version: version);
    final skip = found == null ? 'no OpenGL ES on this machine' : null;
    found?.close();
    group('OpenGL ES $version draws as Flutter does:', () {
      late Gles gles;
      setUp(() => gles = Gles.open(version: version)!);
      tearDown(() => gles.close());

      for (final MapEntry(key: name, value: (cut, box)) in _cases.entries) {
        test(name, () async {
          final map = _toOutput(cut);
          final photo = (_photo(), map * whole as Matrix4);
          final layers = [
            (flag, map * _toSource(box) as Matrix4),
            (above, map * whole as Matrix4),
          ];
          const assets = 'android/src/main/assets/mpx';
          final drawn = gles.lay(
            vertex: File('$assets/layer.vert').readAsStringSync(),
            fragment: File('$assets/layer.frag').readAsStringSync(),
            picture: await _painted(cut.output, [photo]),
            layers: [
              for (final (pixels, unit) in layers)
                _layer(pixels, unit, cut.output),
            ],
          );
          _expectAlike(drawn, await _painted(cut.output, [photo, ...layers]));
        });
      }
    }, skip: skip);
  }

  group('Metal draws as Flutter does:', () {
    late SwiftChecks swift;
    setUpAll(() async {
      swift = await SwiftChecks.compile();
      await _write(swift.file('photo.png'), _photo());
      await _write(swift.file('below.png'), below);
      await _write(swift.file('above.png'), above);
      _writeLoop(swift.file('flag.mpxf'), other, flag);
      _writeLoop(swift.file('other.mpxf'), flag, other);
    });
    tearDownAll(() => swift.close());

    List<String> loop(String name, _Box box) => [
      swift.file(name).path,
      '${box.center.dx}',
      '${box.center.dy}',
      '${box.size.width}',
      '${box.size.height}',
      '${box.degrees * math.pi / 180}',
      '${box.mirrored}',
    ];

    Future<PixelImage> draw(
      _Cut cut, {
      bool isBetween = false,
      int timeUs = 0,
      int startUs = 0,
      List<String> loops = const [],
    }) async {
      final out = swift.file('out.raw');
      final back = Matrix4.inverted(_toOutput(cut)).storage;
      final refusal = await swift.run([
        'draw',
        out.path,
        '${cut.output.width}',
        '${cut.output.height}',
        swift.file('photo.png').path,
        for (final at in [0, 1, 4, 5, 12, 13]) '${back[at]}',
        if (isBetween) swift.file('below.png').path else '-',
        if (isBetween) swift.file('above.png').path else '-',
        '$timeUs',
        '$startUs',
        ...loops,
      ]);
      expect(refusal, isNull);
      return PixelImage(size: cut.output, rgba: out.readAsBytesSync());
    }

    for (final MapEntry(key: name, value: (cut, box)) in _cases.entries) {
      test(name, () async {
        final map = _toOutput(cut);
        final over = map * whole as Matrix4;
        // Half behind the first, and the frame of the other loop at that time.
        final (:center, :size, :degrees, :mirrored) = box;
        final second = (
          center: center + const Offset(30, 10),
          size: size,
          degrees: degrees + 50,
          mirrored: !mirrored,
        );
        final drawn = await draw(
          cut,
          isBetween: true,
          // The second frame of the third round.
          timeUs: 1200000,
          startUs: 700000,
          loops: [...loop('flag.mpxf', box), ...loop('other.mpxf', second)],
        );
        _expectAlike(
          drawn,
          await _painted(cut.output, [
            (_photo(), over),
            (below, over),
            (flag, map * _toSource(box) as Matrix4),
            (other, map * _toSource(second) as Matrix4),
            (above, over),
          ]),
        );
      });
    }

    test('nothing over it leaves the picture as it is', () async {
      final cut = (geometry: _full, output: _source);
      expect((await draw(cut)).rgba, _photo().rgba);
    });
  }, skip: SwiftChecks.skip);
}
