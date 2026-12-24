import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/adjust/adjust_slider.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';

/// Where a drag of a slider may start, and what the thumb does then.
enum AdjustGrip {
  /// On the thumb only.
  thumb,

  /// Anywhere: the thumb moves as far as the finger does.
  relative,

  /// Anywhere: the thumb comes to the finger.
  jump,
}

/// The numbers a slider shows for the stored values.
///
/// A display only: the same stored value looks the same on the picture
/// whatever number stands beside it.
@immutable
final class AdjustScale {
  /// Creates the scale.
  const AdjustScale({this.signed = 100, this.unsigned = 100, this.step});

  /// The number at the end of a slider that goes both ways from 0.
  final double signed;

  /// The number at the end of a slider that starts at 0.
  final double unsigned;

  /// The least change of the number under a finger; null when the slider
  /// moves smoothly.
  final double? step;

  /// The number shown for [value] of [slider], whole.
  int numberOf(double value, AdjustSlider slider) =>
      (value * _endOf(slider)).round();

  /// [value] of [slider] at the nearest [step].
  double snap(double value, AdjustSlider slider) {
    final step = this.step;
    if (step == null) return value;
    final end = _endOf(slider);
    return (value * end / step).round() * step / end;
  }

  double _endOf(AdjustSlider slider) => slider.signed ? signed : unsigned;

  @override
  bool operator ==(Object other) =>
      other is AdjustScale &&
      other.signed == signed &&
      other.unsigned == unsigned &&
      other.step == step;

  @override
  int get hashCode => Object.hash(signed, unsigned, step);
}

/// How the colour controls answer to the user. Every cell is a host's to
/// change.
///
/// | | [$Android] | [$IOS] | [$Desktop] | [$Web] |
/// | --- | --- | --- | --- | --- |
/// | [sections] | tools with tints, blur, curves | tools, tints, blur, curves | as iOS | tools |
/// | [tools] | all | all | all | all but skin |
/// | [scale] | ±100, whole steps | ±100, smooth | ±100, whole steps | ±50 and 100, whole steps |
/// | [grip] | thumb | relative | jump | jump |
/// | [restsAtZero], [notches], [doubleTapResets] | no | yes | no | no |
/// | [hasTintIntensity], [hasBlurIntensity] | no | yes | yes | no |
/// | [blurFalloff] and [blurSize] | 0.15, 0.35 | 0.12, 0.24 | as Android | as Android |
/// | [curvePace] | 3 | 8 | 3 | 3 |
/// | [readout] | 1 s | beside the name | beside the name | beside the name |
/// | [overlaysHide] | no | no | no | 800 ms |
/// | [compares] | yes | yes | yes | no |
///
/// [AdjustTool.skin] is listed only for a picture with a face, whatever
/// [tools] says (`AdjustController.hasFace`). The desktop has the controls
/// only where a host turned them on.
@immutable
final class AdjustPolicy {
  /// Creates a policy; the defaults are [$Android]'s.
  const AdjustPolicy({
    this.sections = const [
      {AdjustSection.tools, AdjustSection.tints},
      {AdjustSection.blur},
      {AdjustSection.curves},
    ],
    this.tools = _allTools,
    this.scale = const AdjustScale(step: 1),
    this.grip = AdjustGrip.thumb,
    this.thumbSlack = 12,
    this.restsAtZero = false,
    this.notches = false,
    this.doubleTapResets = false,
    this.swatches = _swatches,
    this.tintIntensity = 0.5,
    this.hasTintIntensity = false,
    this.blurSize = 0.35,
    this.blurFalloff = 0.15,
    this.blurIntensity = 0.5,
    this.hasBlurIntensity = false,
    this.curvePace = 3,
    this.readout = const Duration(seconds: 1),
    this.overlaysHide,
    this.compares = true,
  });

  /// Android's behaviour.
  static const AdjustPolicy $Android = AdjustPolicy();

  /// iOS's behaviour.
  static const AdjustPolicy $IOS = AdjustPolicy(
    sections: _apart,
    scale: AdjustScale(),
    grip: AdjustGrip.relative,
    restsAtZero: true,
    notches: true,
    doubleTapResets: true,
    hasTintIntensity: true,
    blurSize: 0.24,
    blurFalloff: 0.12,
    hasBlurIntensity: true,
    curvePace: 8,
    readout: null,
  );

  /// The behaviour of macOS, Windows and Linux.
  static const AdjustPolicy $Desktop = AdjustPolicy(
    sections: _apart,
    grip: AdjustGrip.jump,
    thumbSlack: 0,
    hasTintIntensity: true,
    hasBlurIntensity: true,
    readout: null,
  );

  /// A browser's behaviour, on a phone or a computer.
  static const AdjustPolicy $Web = AdjustPolicy(
    sections: [
      {AdjustSection.tools},
    ],
    tools: [
      AdjustTool.enhance,
      AdjustTool.exposure,
      AdjustTool.contrast,
      AdjustTool.saturation,
      AdjustTool.warmth,
      AdjustTool.fade,
      AdjustTool.highlights,
      AdjustTool.shadows,
      AdjustTool.vignette,
      AdjustTool.grain,
      AdjustTool.sharpen,
    ],
    scale: AdjustScale(signed: 50, step: 1),
    grip: AdjustGrip.jump,
    thumbSlack: 0,
    readout: null,
    overlaysHide: Duration(milliseconds: 800),
    compares: false,
  );

  static const List<Set<AdjustSection>> _apart = [
    {AdjustSection.tools},
    {AdjustSection.tints},
    {AdjustSection.blur},
    {AdjustSection.curves},
  ];

  static const List<AdjustTool> _allTools = [
    AdjustTool.skin,
    AdjustTool.enhance,
    AdjustTool.exposure,
    AdjustTool.contrast,
    AdjustTool.saturation,
    AdjustTool.warmth,
    AdjustTool.fade,
    AdjustTool.highlights,
    AdjustTool.shadows,
    AdjustTool.vignette,
    AdjustTool.grain,
    AdjustTool.sharpen,
  ];

  static const Map<AdjustTintRange, List<EditColor>> _swatches = {
    AdjustTintRange.shadows: [
      EditColor(0xFFFF4D4D),
      EditColor(0xFFF48022),
      EditColor(0xFFFFCD00),
      EditColor(0xFF81D281),
      EditColor(0xFF71C5D6),
      EditColor(0xFF0072BC),
      EditColor(0xFF662D91),
    ],
    AdjustTintRange.highlights: [
      EditColor(0xFFEF9286),
      EditColor(0xFFEACEA2),
      EditColor(0xFFF2E17C),
      EditColor(0xFFA4EDAE),
      EditColor(0xFF89DCE5),
      EditColor(0xFF2E8BC8),
      EditColor(0xFFCD98E5),
    ],
  };

  /// The preset for [environment].
  static AdjustPolicy forEnvironment(EditEnvironment environment) =>
      switch (environment.platform) {
        EditPlatform.android => $Android,
        EditPlatform.iOS => $IOS,
        EditPlatform.macOS || EditPlatform.desktop => $Desktop,
        EditPlatform.web => $Web,
      };

  /// The tabs of the controls, and what is on each.
  final List<Set<AdjustSection>> sections;

  /// The slider tools, in the order they are listed.
  final List<AdjustTool> tools;

  /// The numbers the sliders show.
  final AdjustScale scale;

  /// Where a drag of a slider may start.
  final AdjustGrip grip;

  /// How far beside the thumb a finger still holds it, in logical pixels.
  final double thumbSlack;

  /// Whether the thumb rests at 0 for its own width on a slider that goes
  /// both ways, so that 0 is easy to hit.
  final bool restsAtZero;

  /// Whether reaching an end or 0 may be felt.
  final bool notches;

  /// Whether a double tap on a slider takes it back to 0, and one on the
  /// curves takes the open one back to a straight line.
  final bool doubleTapResets;

  /// The colours of the tints. "None" is not one of them.
  final Map<AdjustTintRange, List<EditColor>> swatches;

  /// The intensity a newly picked tint gets, 0 to 1.
  final double tintIntensity;

  /// Whether a tint has a slider for its intensity.
  final bool hasTintIntensity;

  /// Where a newly picked blur is whole, as `RegionalBlur.size`.
  final double blurSize;

  /// Where a newly picked blur begins, as `RegionalBlur.falloff`.
  final double blurFalloff;

  /// How strong a newly picked blur is, 0 to 1.
  final double blurIntensity;

  /// Whether the blur has a slider for its intensity.
  final bool hasBlurIntensity;

  /// How many logical pixels a finger goes up or down to move a tone by one
  /// hundredth.
  final double curvePace;

  /// How long after its last change a slider's number stands in place of its
  /// name; null when both show always.
  final Duration? readout;

  /// How long after a slider's last change what lies over the picture stays
  /// out of sight; null when it stays in sight.
  final Duration? overlaysHide;

  /// Whether holding the picture shows it without the colour changes.
  final bool compares;

  /// This policy with the given fields replaced. [readout] and [overlaysHide]
  /// are functions, so that they can be replaced by null.
  AdjustPolicy copyWith({
    List<Set<AdjustSection>>? sections,
    List<AdjustTool>? tools,
    AdjustScale? scale,
    AdjustGrip? grip,
    double? thumbSlack,
    bool? restsAtZero,
    bool? notches,
    bool? doubleTapResets,
    Map<AdjustTintRange, List<EditColor>>? swatches,
    double? tintIntensity,
    bool? hasTintIntensity,
    double? blurSize,
    double? blurFalloff,
    double? blurIntensity,
    bool? hasBlurIntensity,
    double? curvePace,
    ValueGetter<Duration?>? readout,
    ValueGetter<Duration?>? overlaysHide,
    bool? compares,
  }) => AdjustPolicy(
    sections: sections ?? this.sections,
    tools: tools ?? this.tools,
    scale: scale ?? this.scale,
    grip: grip ?? this.grip,
    thumbSlack: thumbSlack ?? this.thumbSlack,
    restsAtZero: restsAtZero ?? this.restsAtZero,
    notches: notches ?? this.notches,
    doubleTapResets: doubleTapResets ?? this.doubleTapResets,
    swatches: swatches ?? this.swatches,
    tintIntensity: tintIntensity ?? this.tintIntensity,
    hasTintIntensity: hasTintIntensity ?? this.hasTintIntensity,
    blurSize: blurSize ?? this.blurSize,
    blurFalloff: blurFalloff ?? this.blurFalloff,
    blurIntensity: blurIntensity ?? this.blurIntensity,
    hasBlurIntensity: hasBlurIntensity ?? this.hasBlurIntensity,
    curvePace: curvePace ?? this.curvePace,
    readout: readout == null ? this.readout : readout(),
    overlaysHide: overlaysHide == null ? this.overlaysHide : overlaysHide(),
    compares: compares ?? this.compares,
  );

  @override
  bool operator ==(Object other) =>
      other is AdjustPolicy &&
      _sameSections(other.sections, sections) &&
      listEquals(other.tools, tools) &&
      other.scale == scale &&
      other.grip == grip &&
      other.thumbSlack == thumbSlack &&
      other.restsAtZero == restsAtZero &&
      other.notches == notches &&
      other.doubleTapResets == doubleTapResets &&
      _sameSwatches(other.swatches, swatches) &&
      other.tintIntensity == tintIntensity &&
      other.hasTintIntensity == hasTintIntensity &&
      other.blurSize == blurSize &&
      other.blurFalloff == blurFalloff &&
      other.blurIntensity == blurIntensity &&
      other.hasBlurIntensity == hasBlurIntensity &&
      other.curvePace == curvePace &&
      other.readout == readout &&
      other.overlaysHide == overlaysHide &&
      other.compares == compares;

  static bool _sameSections(
    List<Set<AdjustSection>> a,
    List<Set<AdjustSection>> b,
  ) =>
      a.length == b.length &&
      a.indexed.every((entry) => setEquals(entry.$2, b[entry.$1]));

  static bool _sameSwatches(
    Map<AdjustTintRange, List<EditColor>> a,
    Map<AdjustTintRange, List<EditColor>> b,
  ) => AdjustTintRange.values.every((range) => listEquals(a[range], b[range]));

  @override
  int get hashCode => Object.hashAll([
    Object.hashAll(sections.map(Object.hashAllUnordered)),
    Object.hashAll(tools),
    scale,
    grip,
    thumbSlack,
    restsAtZero,
    notches,
    doubleTapResets,
    Object.hashAll([
      for (final range in AdjustTintRange.values) ...?swatches[range],
    ]),
    tintIntensity,
    hasTintIntensity,
    blurSize,
    blurFalloff,
    blurIntensity,
    hasBlurIntensity,
    curvePace,
    readout,
    overlaysHide,
    compares,
  ]);
}
