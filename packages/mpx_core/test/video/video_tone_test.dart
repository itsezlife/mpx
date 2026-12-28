import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

void main() {
  test('holds every number at its documented place', () {
    final tone = VideoTone.of(
      AdjustPart(
        values: const {
          AdjustTool.shadows: 1,
          AdjustTool.highlights: -1,
          AdjustTool.contrast: 0.5,
          AdjustTool.fade: 0.25,
          AdjustTool.saturation: -0.5,
          AdjustTool.exposure: 0.75,
          AdjustTool.warmth: -0.25,
          AdjustTool.vignette: 0.5,
        },
        tints: {
          AdjustTintRange.shadows: AdjustTint(
            const EditColor(0xFFFF0000),
            intensity: 0.5,
          ),
          AdjustTintRange.highlights: AdjustTint(
            const EditColor(0xFF0000FF),
            intensity: 0.25,
          ),
        },
      ),
    )!;
    final expected = [
      1.55, 0.25, 1.15, 0.25, 0.5, //
      1, 0, 0, 1, //
      0, 0, 1, 0.5, //
      0.75, -0.25, 0, 0.5,
    ];
    expect(tone.values, hasLength(17));
    for (final (index, value) in expected.indexed) {
      expect(tone.values[index], closeTo(value, 1e-9), reason: 'at $index');
    }
    expect(tone.curves, isNull);
  });

  test('carries the table of changed curves', () {
    final tone = VideoTone.of(
      AdjustPart(
        curves: ToneCurves(red: ToneCurve(const [1, 0.75, 0.5, 0.25, 0])),
      ),
    )!;
    final curves = tone.curves!;
    expect(curves, isA<Uint8List>());
    expect(curves, hasLength(256 * 2 * 4));
    // Red falls in the first row, is untouched in the row of all; opaque.
    expect([curves[0], curves[255 * 4]], [255, 0]);
    expect([curves[256 * 4], curves[511 * 4]], [0, 255]);
    expect(curves[3], 255);
  });

  test('is null for what a video shows untouched', () {
    expect(VideoTone.of(null), isNull);
    expect(VideoTone.of(AdjustPart()), isNull);
    expect(
      VideoTone.of(
        AdjustPart(
          values: const {
            AdjustTool.grain: 1,
            AdjustTool.sharpen: 1,
            AdjustTool.enhance: 1,
            AdjustTool.skin: 1,
          },
        ),
      ),
      isNull,
    );
  });

  // Drawn from each frame's own brightness it pulses and pumps: ADR 0014. A
  // chain that takes it up must settle that first.
  test('enhance is for stills: no video has it', () {
    expect(VideoTone.support.tools, isNot(contains(AdjustTool.enhance)));
    final part = AdjustPart(
      values: const {AdjustTool.exposure: 0.5, AdjustTool.enhance: 0.5},
    );
    expect(VideoTone.support.of(part), isNot(part), reason: 'can be told');
  });

  test('leaves grain out beside a tool it holds', () {
    final part = AdjustPart(
      values: const {AdjustTool.exposure: 0.5, AdjustTool.grain: 1},
    );
    expect(VideoTone.of(part)!.values[15], 0);
    expect(
      VideoTone.of(part),
      VideoTone.of(AdjustPart(values: const {AdjustTool.exposure: 0.5})),
    );
  });

  test('the parity cases cover every tool a video has, and each one changes '
      'the picture', () {
    final cases = VideoToneParity.cases;
    for (final tool in VideoTone.support.tools) {
      expect(
        cases.values.where(
          (part) => part.values.length == 1 && part.values.containsKey(tool),
        ),
        hasLength(2),
        reason: tool.name,
      );
    }
    final frame = PixelImage(
      size: const MediaDimensions(8, 4),
      rgba: Uint8List.fromList([
        // Greys from black to white, then colours.
        for (var i = 0; i < 16; i++) ...[i * 17, i * 17, i * 17, 255],
        for (var i = 0; i < 16; i++) ...[i * 16, 255 - i * 14, 128, 255],
      ]),
    );
    for (final MapEntry(key: name, value: part) in cases.entries) {
      final changed = VideoToneParity.expected(frame, part);
      expect(
        VideoToneParity.difference(changed, frame),
        greaterThan(1),
        reason: name,
      );
    }
    expect(VideoToneParity.expected(frame, null), same(frame));
    expect(VideoToneParity.difference(frame, frame), 0);
  });
}
