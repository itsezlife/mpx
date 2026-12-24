import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

/// The picture of a test: 400 x 300, worked on at half of it, opaque.
final class FakeCutoutPicture implements CutoutPicture {
  static const MediaDimensions still = MediaDimensions(200, 150);

  /// The alpha of every pixel of the still.
  int alpha = 0xFF;

  int reads = 0;

  /// The subjects of each mask made.
  final List<List<SegmentedInstance>> masks = [];

  /// Holds the next masks back until it completes.
  Completer<void>? gate;
  Error? failure;

  @override
  Future<PixelImage> readStill() async {
    reads++;
    return PixelImage(
      size: still,
      rgba: Uint8List(still.width * still.height * 4)
        ..fillRange(0, still.width * still.height * 4, alpha),
    );
  }

  @override
  Future<RecipeAssetId> addMask(
    MediaDimensions size,
    List<SegmentedInstance> subjects,
    CutoutEdge edge,
  ) async {
    await gate?.future;
    if (failure case final failure?) throw failure;
    expect(size, still);
    masks.add(subjects);
    return RecipeAssetId('mask-${masks.length}.png');
  }

  @override
  Future<void> shown() async {}
}

/// Plays a user on the cutout of a 400 x 300 picture shown at its own size,
/// with one subject at (40, 40) to (120, 120) and one at (240, 100) to
/// (360, 260).
final class CutoutDriver {
  CutoutDriver({
    CutoutPolicy policy = CutoutPolicy.$Android,
    CutoutPart? part,
  }) {
    cutout = CutoutController(
      source: const MediaDimensions(400, 300),
      part: part,
      picture: picture,
      policy: policy,
    )..addEventListener(events.add);
    addTearDown(cutout.dispose);
    show();
  }

  static final List<SegmentedInstance> subjects = [
    FakeSubjectSegmenter.rectangle(20, 20, 40, 40),
    FakeSubjectSegmenter.rectangle(120, 50, 60, 80),
  ];

  final FakeCutoutPicture picture = FakeCutoutPicture();
  late final FakeSubjectSegmenter segmenter = FakeSubjectSegmenter(
    find: (_) => subjects,
  );
  late final CutoutController cutout;
  final List<CutoutEvent> events = [];

  int get steps => events.whereType<CutoutEvent$Step>().length;

  /// The picture whole on a canvas of its own size, or [zoom] times larger.
  void show({double zoom = 1}) => cutout.viewChanged(
    CanvasView(
      size: const Size(400, 300),
      area: const Rect.fromLTWH(0, 0, 400, 300),
      result: Rect.fromLTWH(0, 0, 400 * zoom, 300 * zoom),
      matrix: Float64List(16)
        ..[0] = zoom
        ..[5] = zoom
        ..[10] = 1
        ..[15] = 1,
      zoom: zoom,
    ),
  );

  /// Lets every microtask and zero timer run.
  Future<void> pump() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<void> look() async {
    cutout.look(segmenter);
    await pump();
  }

  bool down(double x, double y, {int id = 1}) =>
      cutout.pointerDown(CanvasPointer(id, Offset(x, y)));
  void move(double x, double y, {int id = 1}) =>
      cutout.pointerMove(CanvasPointer(id, Offset(x, y)));
  void up(double x, double y, {int id = 1}) =>
      cutout.pointerUp(CanvasPointer(id, Offset(x, y)));

  void tap(double x, double y) {
    down(x, y);
    up(x, y);
  }

  void stroke() {
    down(100, 100);
    move(150, 100);
    up(150, 100);
  }

  /// Taps the first subject and lets the rest go.
  Future<void> cut() async {
    expect(cutout.startPick(), isTrue);
    tap(80, 80);
    cutout.advance(const Duration(seconds: 1));
    await pump();
    expect(cutout.value.phase, const CutoutPhase$Idle());
  }
}
