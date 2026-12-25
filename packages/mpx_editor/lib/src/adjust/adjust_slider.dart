import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// A group of colour controls.
enum AdjustSection {
  /// The slider tools.
  tools,

  /// The tints.
  tints,

  /// The regional blur.
  blur,

  /// The tone curves.
  curves,
}

/// Something a slider sets.
@immutable
sealed class AdjustSlider {
  const AdjustSlider();

  /// The value of [tool].
  const factory AdjustSlider.tool(AdjustTool tool) = AdjustSlider$Tool;

  /// How strong the tint of [range] is.
  const factory AdjustSlider.tint(AdjustTintRange range) = AdjustSlider$Tint;

  /// How strong the regional blur is.
  const factory AdjustSlider.blur() = AdjustSlider$Blur;

  /// Whether it goes both ways from 0, which then lies in the middle.
  bool get signed;

  /// The lowest value: -1 or 0.
  double get min => signed ? -1 : 0;

  /// The highest value.
  double get max => 1;
}

/// The slider of a tool.
final class AdjustSlider$Tool extends AdjustSlider {
  /// Creates the slider.
  const AdjustSlider$Tool(this.tool);

  /// The tool.
  final AdjustTool tool;

  @override
  bool get signed => tool.signed;

  @override
  bool operator ==(Object other) =>
      other is AdjustSlider$Tool && other.tool == tool;

  @override
  int get hashCode => Object.hash(AdjustSlider$Tool, tool);

  @override
  String toString() => tool.name;
}

/// The slider of a tint's intensity.
final class AdjustSlider$Tint extends AdjustSlider {
  /// Creates the slider.
  const AdjustSlider$Tint(this.range);

  /// The tones the tint colours.
  final AdjustTintRange range;

  @override
  bool get signed => false;

  @override
  bool operator ==(Object other) =>
      other is AdjustSlider$Tint && other.range == range;

  @override
  int get hashCode => Object.hash(AdjustSlider$Tint, range);

  @override
  String toString() => 'tint(${range.name})';
}

/// The slider of the regional blur's intensity.
final class AdjustSlider$Blur extends AdjustSlider {
  /// Creates the slider.
  const AdjustSlider$Blur();

  @override
  bool get signed => false;

  @override
  bool operator ==(Object other) => other is AdjustSlider$Blur;

  @override
  int get hashCode => (AdjustSlider$Blur).hashCode;

  @override
  String toString() => 'blur';
}

/// Where a slider lies on the screen, along the way its thumb goes.
@immutable
final class AdjustTrack {
  /// Creates the track. [start] may be greater than [end]: a slider that runs
  /// from right to left.
  const AdjustTrack({required this.start, required this.end, this.thumb = 0});

  /// The thumb's centre at the lowest value.
  final double start;

  /// The thumb's centre at the highest value.
  final double end;

  /// The thumb's diameter.
  final double thumb;

  /// The value of [slider] with the thumb's centre at [position], which may
  /// lie past the ends. With [restsAtZero] the middle of a slider that goes
  /// both ways holds 0 for the width of the thumb.
  double valueAt(
    double position,
    AdjustSlider slider, {
    bool restsAtZero = false,
  }) {
    final length = end - start;
    if (length == 0) return slider.min;
    final fraction = ((position - start) / length).clamp(0.0, 1.0);
    if (!slider.signed) return fraction;
    final value = fraction * 2 - 1;
    final rest = restsAtZero ? _rest : 0.0;
    if (value.abs() <= rest) return 0;
    return (value - rest * value.sign) / (1 - rest);
  }

  /// Where the thumb's centre is at [value] of [slider]: [valueAt] the other
  /// way round.
  double positionOf(
    double value,
    AdjustSlider slider, {
    bool restsAtZero = false,
  }) {
    final double fraction;
    if (slider.signed) {
      final rest = restsAtZero ? _rest : 0.0;
      fraction = (value * (1 - rest) + rest * value.sign + 1) / 2;
    } else {
      fraction = value;
    }
    return start + (end - start) * fraction;
  }

  // Half the resting stretch, as a part of the way from the middle to an end.
  // Never all of it, however short the track.
  double get _rest => (thumb / (end - start).abs()).clamp(0.0, 0.5);

  @override
  bool operator ==(Object other) =>
      other is AdjustTrack &&
      other.start == start &&
      other.end == end &&
      other.thumb == thumb;

  @override
  int get hashCode => Object.hash(start, end, thumb);
}
