/// Freehand strokes, for every tool that draws them: a pointer's way becomes
/// a `StrokePath` of the recipe, and that becomes the shape that is filled.
/// Under the engines, so that a brush of the paint and one on a mask feel and
/// look the same without knowing each other.
library;

export 'stroke_dynamics.dart';
export 'stroke_outline.dart';
export 'stroke_sampler.dart';
