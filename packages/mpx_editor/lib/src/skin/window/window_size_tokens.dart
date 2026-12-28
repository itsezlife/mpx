import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';

/// The size line of the window form: a wedge at the window's edge that opens
/// under the pointer.
@immutable
final class EditorWindowSizeTokens {
  /// Creates tokens; the defaults are the preset look.
  const EditorWindowSizeTokens({
    this.length = 232,
    this.leastLength = 96,
    this.top = 23,
    this.bottom = 4,
    this.restTop = 4,
    this.restBottom = 6,
    this.centre = 23.5,
    this.near = 24,
    this.reach = 4,
    this.track = const Color(0x60FFFFFF),
    this.trackOpen = const Color(0xB0FFFFFF),
    this.knob = const Color(0xF4FFFFFF),
    this.leastKnob = 3.4,
    this.mostKnob = 25,
    this.opens = const Duration(milliseconds: 200),
    this.glides = const Duration(milliseconds: 140),
    this.curve = Curves.easeOutCirc,
  });

  /// How long the line is where the window has the room.
  final double length;

  /// Shorter than this it is no use, and is not there.
  final double leastLength;

  /// How wide it is at the largest size, open.
  final double top;

  /// And at the smallest.
  final double bottom;

  /// How wide it is at the largest size, at rest. Its middle is on the
  /// window's edge then: a half is seen.
  final double restTop;

  /// And at the smallest.
  final double restBottom;

  /// How far its middle is from the window's edge when it is open.
  final double centre;

  /// How near to the edge a pointer opens it, along the whole picture.
  final double near;

  /// How far from what is seen of it a press still takes it.
  final double reach;

  /// The line at rest.
  final Color track;

  /// The line when it is open.
  final Color trackOpen;

  /// The knob.
  final Color knob;

  /// How large the knob is at the least size.
  final double leastKnob;

  /// And at the largest.
  final double mostKnob;

  /// How long the line takes to open and to close, a part of the way a part
  /// of it.
  final Duration opens;

  /// How long the knob takes to the size of another brush.
  final Duration glides;

  /// The curve of both.
  final Curve curve;

  /// These tokens with the given fields replaced.
  EditorWindowSizeTokens copyWith({
    double? length,
    double? leastLength,
    double? top,
    double? bottom,
    double? restTop,
    double? restBottom,
    double? centre,
    double? near,
    double? reach,
    Color? track,
    Color? trackOpen,
    Color? knob,
    double? leastKnob,
    double? mostKnob,
    Duration? opens,
    Duration? glides,
    Curve? curve,
  }) => EditorWindowSizeTokens(
    length: length ?? this.length,
    leastLength: leastLength ?? this.leastLength,
    top: top ?? this.top,
    bottom: bottom ?? this.bottom,
    restTop: restTop ?? this.restTop,
    restBottom: restBottom ?? this.restBottom,
    centre: centre ?? this.centre,
    near: near ?? this.near,
    reach: reach ?? this.reach,
    track: track ?? this.track,
    trackOpen: trackOpen ?? this.trackOpen,
    knob: knob ?? this.knob,
    leastKnob: leastKnob ?? this.leastKnob,
    mostKnob: mostKnob ?? this.mostKnob,
    opens: opens ?? this.opens,
    glides: glides ?? this.glides,
    curve: curve ?? this.curve,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorWindowSizeTokens &&
      other.length == length &&
      other.leastLength == leastLength &&
      other.top == top &&
      other.bottom == bottom &&
      other.restTop == restTop &&
      other.restBottom == restBottom &&
      other.centre == centre &&
      other.near == near &&
      other.reach == reach &&
      other.track == track &&
      other.trackOpen == trackOpen &&
      other.knob == knob &&
      other.leastKnob == leastKnob &&
      other.mostKnob == mostKnob &&
      other.opens == opens &&
      other.glides == glides &&
      other.curve == curve;

  @override
  int get hashCode => Object.hash(
    length,
    leastLength,
    top,
    bottom,
    restTop,
    restBottom,
    centre,
    near,
    reach,
    track,
    trackOpen,
    knob,
    leastKnob,
    mostKnob,
    opens,
    glides,
    curve,
  );
}
