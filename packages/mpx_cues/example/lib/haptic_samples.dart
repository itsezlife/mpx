import 'package:mpx_cues/mpx_cues.dart';

/// Patterns to feel, by what a hand should make of them.
const Map<String, HapticPattern> hapticSamples = {
  'one short buzz': HapticPattern([
    HapticSegment.on(Duration(milliseconds: 200)),
  ], nearest: HapticKind.notification),
  'one buzz of a second': HapticPattern([
    HapticSegment.on(Duration(seconds: 1)),
  ], nearest: HapticKind.notification),
  'two buzzes': HapticPattern([
    HapticSegment.on(Duration(milliseconds: 200)),
    HapticSegment.off(Duration(milliseconds: 100)),
    HapticSegment.on(Duration(milliseconds: 200)),
  ], nearest: HapticKind.notification),
  'three buzzes, each stronger': HapticPattern([
    HapticSegment.on(Duration(milliseconds: 250), strength: 0.2),
    HapticSegment.off(Duration(milliseconds: 250)),
    HapticSegment.on(Duration(milliseconds: 250), strength: 0.5),
    HapticSegment.off(Duration(milliseconds: 250)),
    HapticSegment.on(Duration(milliseconds: 250), strength: 1),
  ], nearest: HapticKind.heavy),
};
