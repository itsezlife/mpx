import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

/// Plays the canvas and the fingers of the entities: a 4000 x 3000 picture
/// shown whole at a tenth of its size, and time that passes only when told.
final class EntitiesDriver {
  EntitiesDriver(
    EntitiesPolicy policy, {
    List<EditEntity> entities = const [],
    CanvasView? view,
    bool isShown = true,
  }) : tool = EntitiesController(
         source: picture,
         part: entities.isEmpty ? null : EntitiesPart(entities),
         policy: policy,
         measureText: (text) => SourceSize(1000, 400),
       ) {
    if (isShown) tool.viewChanged(view ?? whole);
    tool.addEventListener(events.add);
  }

  static const picture = MediaDimensions(4000, 3000);

  /// The whole picture, at the canvas's corner.
  static final CanvasView whole = viewOf();

  /// The result of [result] on the canvas, turned by [degrees], mirrored and
  /// [scale] logical pixels for a source pixel, about its middle.
  static CanvasView viewOf({
    Rect result = const Rect.fromLTWH(0, 0, 400, 300),
    Rect? area,
    double degrees = 0,
    bool mirrored = false,
    double scale = 0.1,
  }) {
    final angle = degrees * math.pi / 180;
    final flip = mirrored ? -1.0 : 1.0;
    final x = Offset(math.cos(angle), math.sin(angle)) * scale * flip;
    final y = Offset(-math.sin(angle), math.cos(angle)) * scale;
    final origin = result.center - x * 2000 - y * 1500;
    return CanvasView(
      size: const Size(400, 300),
      area: area ?? const Rect.fromLTWH(0, 0, 400, 300),
      result: result,
      matrix: Float64List(16)
        ..[0] = x.dx
        ..[1] = x.dy
        ..[4] = y.dx
        ..[5] = y.dy
        ..[10] = 1
        ..[12] = origin.dx
        ..[13] = origin.dy
        ..[15] = 1,
    );
  }

  /// A sticker 80 logical pixels wide, its middle at [at] on [whole].
  static EditEntity$Host sticker({
    String id = 'sticker',
    Offset at = const Offset(100, 120),
    double degrees = 0,
    double scale = 1,
  }) => EditEntity$Host(
    id: EntityId(id),
    placement: EntityPlacement(
      center: SourcePoint(at.dx * 10, at.dy * 10),
      angle: EditAngle.degrees(degrees),
      scale: scale,
    ),
    content: HostContentKey('host/$id'),
    hint: HostContentHint.sticker,
    baseSize: SourceSize(800, 800),
    animated: false,
  );

  /// A text 100 x 40 logical pixels, its middle at [at] on [whole].
  static EditEntity$Text text({
    String id = 'text',
    Offset at = const Offset(100, 120),
    String says = 'Hello',
  }) => EditEntity$Text(
    id: EntityId(id),
    placement: EntityPlacement(center: SourcePoint(at.dx * 10, at.dy * 10)),
    text: says,
    style: EntityTextStyle.filled,
    color: const EditColor(0xFFFFFFFF),
    typeface: const TypefaceKey('default'),
    align: EntityTextAlign.center,
    size: 1 / 9,
    maxWidth: 3980,
  );

  /// A photo 80 logical pixels wide.
  static EditEntity$Photo photo({
    String id = 'photo',
    Offset at = const Offset(100, 120),
  }) => EditEntity$Photo(
    id: EntityId(id),
    placement: EntityPlacement(center: SourcePoint(at.dx * 10, at.dy * 10)),
    asset: RecipeAssetId('$id.jpg'),
    baseSize: SourceSize(800, 800),
  );

  final EntitiesController tool;
  final List<EntitiesEvent> events = [];
  Duration _now = Duration.zero;

  EntitiesState get state => tool.value;
  EntitiesPhase get phase => state.phase;
  List<EditEntity> get entities => state.part?.entities ?? const [];
  EditEntity entity([String id = 'sticker']) =>
      entities.firstWhere((entity) => entity.id.value == id);

  /// Where the middle of [id] is on [whole].
  Offset at([String id = 'sticker']) {
    final center = entity(id).placement.center;
    return Offset(center.x / 10, center.y / 10);
  }

  EntityMenu? get menu => switch (phase) {
    EntitiesPhase$Menu(:final menu) => menu,
    _ => null,
  };

  List<EntitiesPart?> get steps => [
    for (final event in events)
      if (event case EntitiesEvent$Step(:final part)) part,
  ];

  int haptics(EntityHaptic haptic) =>
      events.where((event) => event == EntitiesEvent$Haptic(haptic)).length;

  /// Lets [milliseconds] pass in frames of ten.
  void pass(int milliseconds) {
    for (var i = 0; i < milliseconds; i += 10) {
      _now += const Duration(milliseconds: 10);
      tool.advance(const Duration(milliseconds: 10));
    }
  }

  CanvasPointer _pointer(
    int id,
    Offset at, {
    bool isSecondary = false,
    bool shift = false,
  }) => CanvasPointer(
    id,
    at,
    time: _now,
    isSecondary: isSecondary,
    isConstrained: shift,
  );

  bool down(Offset at, {int id = 1, bool isSecondary = false}) =>
      tool.pointerDown(_pointer(id, at, isSecondary: isSecondary));

  void move(Offset at, {int id = 1, bool shift = false}) =>
      tool.pointerMove(_pointer(id, at, shift: shift));

  void up(Offset at, {int id = 1}) => tool.pointerUp(_pointer(id, at));

  void tap(Offset at) {
    down(at);
    up(at);
  }

  void rightClick(Offset at) {
    down(at, isSecondary: true);
    up(at);
  }

  /// One finger from [from] by [by], left down where it came to rest. The
  /// first pixels go to the slop, on top of [by].
  void drag(Offset from, Offset by) {
    final slop = tool.policy.dragSlop;
    final start = from - by / by.distance * slop;
    down(start);
    for (var i = 1; i <= 40; i++) {
      pass(10);
      move(Offset.lerp(start, from + by, i / 40)!);
    }
    pass(100);
    move(from + by);
  }
}
