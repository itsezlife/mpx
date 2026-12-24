import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/policy/policy.dart';

/// How the cutout answers.
///
/// | | [$Android] | [$IOS] | [$Desktop] | [$Web] |
/// | --- | --- | --- | --- | --- |
/// | [edge] of a cut subject | soft | smoothed, then sharpened | as iOS | as iOS |
/// | [picksAllBeside]: a tap beside every subject | does nothing | cuts out all of them | does nothing | does nothing |
/// | [minSize] to [maxSize] of the brush | 2 to 8 % | 0.2 to 7 % | 0.5 to 10 % | 0.5 to 10 % |
/// | [maxStrokes] | 1000 | 500 | 1000 | 1000 |
///
/// Where nothing is found the whole picture is the object on every platform:
/// there is nothing to pick, and cutting by hand goes on.
@immutable
final class CutoutPolicy {
  /// Creates a policy; the defaults are [$Android]'s.
  const CutoutPolicy({
    this.edge = const CutoutEdge(blur: 0.002),
    this.picksAllBeside = false,
    this.minSize = 0.02,
    this.maxSize = 0.08,
    this.step = 5,
    this.maxStrokes = 1000,
    this.retry = const Duration(seconds: 2),
    this.dissolve = const Duration(milliseconds: 350),
    this.dissolveCurve = Curves.easeOut,
    this.outline = 0.5,
    this.leastOutline = 0.1,
    this.ghost = 0.3,
  }) : assert(minSize > 0 && maxSize >= minSize, 'A brush has a size'),
       assert(maxStrokes > 0, 'maxStrokes must be positive.'),
       assert(leastOutline > 0 && leastOutline <= outline, 'An outline shows');

  /// Android's behaviour.
  static const CutoutPolicy $Android = CutoutPolicy();

  /// iOS's behaviour.
  static const CutoutPolicy $IOS = CutoutPolicy(
    edge: CutoutEdge(blur: 0.006, contrast: 6.6),
    picksAllBeside: true,
    minSize: 0.002,
    maxSize: 0.07,
    step: 2,
    maxStrokes: 500,
  );

  /// The behaviour of macOS, Windows and Linux.
  static const CutoutPolicy $Desktop = CutoutPolicy(
    edge: CutoutEdge(blur: 0.006, contrast: 6.6),
    minSize: 0.005,
    maxSize: 0.1,
    step: 2,
  );

  /// A browser's behaviour, on a phone or a computer.
  static const CutoutPolicy $Web = $Desktop;

  /// The preset for [environment].
  static CutoutPolicy forEnvironment(EditEnvironment environment) =>
      switch (environment.platform) {
        EditPlatform.android => $Android,
        EditPlatform.iOS => $IOS,
        EditPlatform.macOS || EditPlatform.desktop => $Desktop,
        EditPlatform.web => $Web,
      };

  /// How the edge of a cut subject is softened.
  final CutoutEdge edge;

  /// Whether a tap on none of several subjects cuts out all of them; else it
  /// does nothing.
  final bool picksAllBeside;

  /// The brush at its smallest, as a part of the longer side of the whole
  /// result on screen: zoomed in, it takes in less of the picture.
  final double minSize;

  /// The brush at its largest, measured as [minSize].
  final double maxSize;

  /// The least way between two points of a stroke, in logical pixels.
  final double step;

  /// The most strokes on one mask. Past it none is added until some are
  /// undone.
  final int maxStrokes;

  /// How long to wait before looking again for a segmenter that is not ready.
  final Duration retry;

  /// How long what is not picked takes to go.
  final Duration dissolve;

  /// How it goes.
  final Curve dissolveCurve;

  /// The width of an outline that was just turned on, 0 to 1.
  final double outline;

  /// The width the outline's slider starts at: less would not be seen.
  final double leastOutline;

  /// How much of what is cut away is seen while it is restored, 0 to 1.
  final double ghost;

  @override
  bool operator ==(Object other) =>
      other is CutoutPolicy &&
      other.edge == edge &&
      other.picksAllBeside == picksAllBeside &&
      other.minSize == minSize &&
      other.maxSize == maxSize &&
      other.step == step &&
      other.maxStrokes == maxStrokes &&
      other.retry == retry &&
      other.dissolve == dissolve &&
      other.dissolveCurve == dissolveCurve &&
      other.outline == outline &&
      other.leastOutline == leastOutline &&
      other.ghost == ghost;

  @override
  int get hashCode => Object.hash(
    edge,
    picksAllBeside,
    minSize,
    maxSize,
    step,
    maxStrokes,
    retry,
    dissolve,
    dissolveCurve,
    outline,
    leastOutline,
    ghost,
  );
}

/// How the edge of a found subject is made fit to be seen: blurred, then
/// drawn together again by a contrast. A model's edge has steps and stray
/// pixels; the blur takes both away.
@immutable
final class CutoutEdge {
  /// Creates the softening.
  const CutoutEdge({required this.blur, this.contrast = 1})
    : assert(blur >= 0, 'blur is not negative.'),
      assert(contrast >= 1, 'A contrast under 1 leaves a haze.');

  /// The Gaussian's sigma, as a part of the picture's longer side.
  final double blur;

  /// How much steeper the edge is made after it; 1 leaves it as it is.
  final double contrast;

  @override
  bool operator ==(Object other) =>
      other is CutoutEdge && other.blur == blur && other.contrast == contrast;

  @override
  int get hashCode => Object.hash(blur, contrast);
}
