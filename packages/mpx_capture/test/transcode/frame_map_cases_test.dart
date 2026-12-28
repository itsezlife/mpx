import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_core/mpx_core.dart';

/// Where points of a source land in an edited output, as Flutter's canvas
/// puts them. The table is a file so that a native side's unit tests hold its
/// geometry to the same numbers without a device; the cases are those of the
/// integration test `video_edit_test.dart`.
void main() {
  const wide = MediaDimensions(640, 360);
  const tall = MediaDimensions(360, 640);
  const tiny = CompressionPreset.tiny;
  final full = GeometryPart.full(wide);
  final cases = <String, (MediaDimensions, GeometryPart?, CompressionPreset?)>{
    'whole': (wide, null, null),
    'crop': (
      wide,
      GeometryPart(center: SourcePoint(250, 170), size: SourceSize(320, 240)),
      null,
    ),
    'quarter turn': (wide, full.copyWith(quarterTurns: 1), null),
    'half turn': (wide, full.copyWith(quarterTurns: 2), null),
    'three quarter turns': (wide, full.copyWith(quarterTurns: 3), null),
    'mirror': (wide, full.copyWith(mirrored: true), null),
    'free angle': (
      wide,
      GeometryPart(
        center: SourcePoint(280, 180),
        size: SourceSize(320, 200),
        angle: EditAngle.degrees(17),
      ),
      null,
    ),
    'scaled down': (wide, null, tiny),
    'crop angle mirror quarter turn scaled': (
      wide,
      GeometryPart(
        center: SourcePoint(300, 180),
        size: SourceSize(460, 230),
        angle: EditAngle.degrees(-9),
        mirrored: true,
        quarterTurns: 1,
      ),
      tiny,
    ),
    'turned track cropped': (
      tall,
      GeometryPart(center: SourcePoint(190, 250), size: SourceSize(300, 400)),
      null,
    ),
  };

  test('the table of the native tests is what a canvas draws', () {
    const points = [Offset(120, 60), Offset(320, 270)];
    final lines = [
      'name,sourceWidth,sourceHeight,centerX,centerY,width,height,angle,'
          'quarterTurns,mirrored,outputWidth,outputHeight,x1,y1,toX1,toY1,'
          'x2,y2,toX2,toY2',
      for (final MapEntry(key: name, value: (size, geometry, preset))
          in cases.entries)
        _line(name, size, geometry, preset, points),
    ];
    expect(File('test/transcode/frame_map_cases.csv').readAsLinesSync(), lines);
  });
}

String _line(
  String name,
  MediaDimensions size,
  GeometryPart? geometry,
  CompressionPreset? preset,
  List<Offset> points,
) {
  final plan = TranscodePlan.of(
    SourceVideo(
      dimensions: size,
      duration: const Duration(seconds: 2),
      codec: SourceCodec.h264,
      videoBitrate: 2000000,
      frameRate: 30,
    ),
    preset: preset,
    edits: PreparationEdits(
      recipe: EditRecipe(source: RecipeSource(size), geometry: geometry),
      overlay: RecipeAssetId('overlay.png'),
      directory: '/edits',
    ),
  );
  final part = plan.geometry ?? GeometryPart.full(size);
  final output = plan.compression.size;
  final (width, height) = part.quarterTurns.isOdd
      ? (part.size.height, part.size.width)
      : (part.size.width, part.size.height);
  // The canvas calls of an editor's preview, in their order.
  final toOutput = Matrix4.identity()
    ..scaleByDouble(output.width / width, output.height / height, 1, 1)
    ..translateByDouble(width / 2, height / 2, 0, 1)
    ..rotateZ(part.quarterTurns * math.pi / 2)
    ..scaleByDouble(part.mirrored ? -1 : 1, 1, 1, 1)
    ..rotateZ(part.angle.radians)
    ..translateByDouble(-part.center.x, -part.center.y, 0, 1);
  return [
    name,
    size.width,
    size.height,
    part.center.x,
    part.center.y,
    part.size.width,
    part.size.height,
    part.angle.degrees,
    part.quarterTurns,
    part.mirrored,
    output.width,
    output.height,
    for (final point in points) ...[
      point.dx,
      point.dy,
      for (final value in [
        MatrixUtils.transformPoint(toOutput, point).dx,
        MatrixUtils.transformPoint(toOutput, point).dy,
      ])
        value.toStringAsFixed(3),
    ],
  ].join(',');
}
