import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../session/session_driver.dart';
import 'surface_driver.dart';

const _brief = EditBrief(tools: {...SessionDriver.photoTools, EditTool.cutout});

/// It finds the red quarter.
FakeSubjectSegmenter _finding() => FakeSubjectSegmenter(
  find: (_) => [FakeSubjectSegmenter.rectangle(0, 0, 40, 30)],
);

void main() {
  test('the segmenter looks at the photo once it is open, where the brief has '
      'the cutout', () async {
    final segmenter = _finding();
    final driver = await SurfaceDriver.open(
      brief: _brief,
      slots: EditSlots(segmenter: segmenter),
    );
    final cutout = driver.session.session.cutout;
    await SessionDriver.until(() => cutout.value.offer is CutoutOffer$Ready);
    expect(segmenter.stills.single.size, const MediaDimensions(80, 60));

    final other = FakeSubjectSegmenter();
    await SurfaceDriver.open(slots: EditSlots(segmenter: other));
    await SessionDriver.pump();
    expect(other.prepares, 0);
    expect(other.stills, isEmpty);
  });

  test('a surface that goes stops waiting for a model', () async {
    final segmenter = FakeSubjectSegmenter()
      ..availability.value = const SegmentationAvailability.preparing();
    final driver = await SurfaceDriver.open(
      brief: _brief,
      slots: EditSlots(segmenter: segmenter),
    );
    driver.surface.dispose();
    segmenter.availability.value = const SegmentationAvailability.available();
    await SessionDriver.pump();
    expect(segmenter.stills, isEmpty);
  });

  test('back ends the picking, puts the brush away, then leaves', () async {
    final driver = await SurfaceDriver.open(
      brief: _brief,
      slots: EditSlots(segmenter: _finding()),
    );
    final surface = driver.surface;
    final cutout = driver.session.session.cutout;
    await SessionDriver.until(() => cutout.value.canPick);
    driver.goInto(EditTool.cutout);
    expect(surface.offersUndo, isTrue);

    cutout.startPick();
    expect(surface.back(), isTrue);
    expect(cutout.value.phase, const CutoutPhase$Idle());
    cutout.setBrush(MaskMode.erase);
    expect(surface.back(), isTrue);
    expect(cutout.value.brush, isNull);
    expect(surface.value.tool, EditTool.cutout);
    expect(surface.back(), isTrue);
    driver.settle();
    expect(surface.value.tool, isNull);
  });
}
