import 'package:mpx_core/mpx_core.dart';

/// A geometry over the quarters of `RenderFixtures`, and what it leaves.
typedef GeometryCase = ({
  String name,
  GeometryPart? geometry,
  // The size of the result and its quarters, worked out by hand on paper
  // squares: not from the code.
  MediaDimensions size,
  String quarters,
});

/// Every kind of geometry.
final List<GeometryCase> geometryCases = [
  (
    name: 'none',
    geometry: null,
    size: const MediaDimensions(80, 60),
    quarters: 'RG/BY',
  ),
  (
    name: 'crop_right_half',
    geometry: _part(60, 30, 40, 60),
    size: const MediaDimensions(40, 60),
    quarters: 'GG/YY',
  ),
  (
    name: 'turn_1',
    geometry: _part(40, 30, 80, 60, turns: 1),
    size: const MediaDimensions(60, 80),
    quarters: 'BR/YG',
  ),
  (
    name: 'turn_2',
    geometry: _part(40, 30, 80, 60, turns: 2),
    size: const MediaDimensions(80, 60),
    quarters: 'YB/GR',
  ),
  (
    name: 'turn_3',
    geometry: _part(40, 30, 80, 60, turns: 3),
    size: const MediaDimensions(60, 80),
    quarters: 'GY/RB',
  ),
  (
    name: 'mirror',
    geometry: _part(40, 30, 80, 60, mirrored: true),
    size: const MediaDimensions(80, 60),
    quarters: 'GR/YB',
  ),
  // Mirrored first, then turned.
  (
    name: 'mirror_turn_1',
    geometry: _part(40, 30, 80, 60, mirrored: true, turns: 1),
    size: const MediaDimensions(60, 80),
    quarters: 'YG/BR',
  ),
  // The wheel at a right angle shows which way it goes.
  (
    name: 'wheel_90',
    geometry: _part(40, 30, 40, 40, angle: 90),
    size: const MediaDimensions(40, 40),
    quarters: 'BR/YG',
  ),
  (
    name: 'wheel_minus_90_mirror',
    geometry: _part(40, 30, 40, 40, angle: -90, mirrored: true),
    size: const MediaDimensions(40, 40),
    quarters: 'YG/BR',
  ),
  // Turned about its own centre, not the picture's.
  (
    name: 'wheel_30_off_centre',
    geometry: _part(20, 15, 16, 12, angle: 30),
    size: const MediaDimensions(16, 12),
    quarters: 'RR/RR',
  ),
];

GeometryPart _part(
  double x,
  double y,
  double width,
  double height, {
  double angle = 0,
  int turns = 0,
  bool mirrored = false,
}) => GeometryPart(
  center: SourcePoint(x, y),
  size: SourceSize(width, height),
  angle: EditAngle.degrees(angle),
  quarterTurns: turns,
  mirrored: mirrored,
);
