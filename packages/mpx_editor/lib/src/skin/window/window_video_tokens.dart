import 'package:flutter/widgets.dart';
import 'package:mpx_editor/src/skin/editor_tokens.dart';

/// The look of a video in the window form: the timeline with its times, the
/// cover under the play handle, the quality steps with their names, and the
/// sign over a paused picture. How they move is in `EditorMotion`.
@immutable
final class EditorWindowVideoTokens {
  /// Creates tokens; the defaults are the preset look.
  const EditorWindowVideoTokens({
    this.around = const EdgeInsets.fromLTRB(25, 25, 25, 15),
    this.barWidth = 422,
    this.barSide = 20,
    this.barFloor = 16,
    this.bottom = 6,
    this.track = const EditorVideoTokens(
      side: 0,
      strip: 54,
      top: 35,
      bottom: 6,
      handle: 11,
      grip: Size(2, 16),
      playhead: Size(3, 64),
      playheadLine: 1,
      keepsPlayhead: true,
      framesUnderHandles: false,
      cursor: SystemMouseCursors.resizeLeftRight,
      empty: Color(0x26FFFFFF),
      cut: Color(0x80111111),
      gripColor: Color(0x80111111),
      playheadShade: Color(0x80111111),
      word: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: Color(0xFFFFFFFF),
        fontFeatures: [FontFeature.tabularFigures()],
      ),
      stepRest: Color(0x26FFFFFF),
      stepActive: Color(0xFFFFFFFF),
      stepDot: 3.5,
      stepChosen: 5.5,
      stepGap: 4,
      stepLine: 2,
    ),
    this.times = 18,
    this.timesGap = 12,
    this.dot = 5,
    this.dotHeld = 9,
    this.dotRise = 12,
    this.dotColor = const Color(0xFF66C95B),
    this.bubble = 62,
    this.bubbleGap = 8,
    this.bubbleLine = 2,
    this.bubbleColor = const Color(0xFFFFFFFF),
    this.flash = const Color(0xFFFFFFFF),
    this.quality = 32,
    this.qualityGap = 6,
    this.qualityLine = 5.5,
    this.qualityWords = 16,
    this.qualityDot = 0.6,
    this.qualityOff = 0.5,
    this.qualityCursor = SystemMouseCursors.basic,
    this.badge = 68,
    this.badgeGlyph = 24,
    this.badgeFill = const Color(0x80111111),
    this.badgeColor = const Color(0xFFFFFFFF),
  });

  /// `EditorWindowTokens.around` for a video.
  final EdgeInsets around;

  /// `EditorWindowTokens.barWidth` for a video, and the width of its controls.
  final double barWidth;

  /// `EditorWindowTokens.barSide` for a video.
  final double barSide;

  /// `EditorWindowTokens.barFloor` for a video.
  final double barFloor;

  /// Under the controls, beside the gap between two bars.
  final double bottom;

  /// The timeline and its handles, the type of the times and of the names, and
  /// the line of the quality steps: `stepRest` between them, `stepActive` on
  /// them.
  final EditorVideoTokens track;

  /// The height of the row with the times and the size, at the timeline's top.
  final double times;

  /// Between the times and the size; without that much room there are only the
  /// times.
  final double timesGap;

  /// The dot over the frame that is the cover, across.
  final double dot;

  /// The same while the play handle is held.
  final double dotHeld;

  /// How far over the strip the middle of the dot is.
  final double dotRise;

  /// The dot.
  final Color dotColor;

  /// The longer side of the bubble with the cover's picture.
  final double bubble;

  /// Between the bubble and the timeline.
  final double bubbleGap;

  /// The line around the bubble.
  final double bubbleLine;

  /// The colour of [bubbleLine].
  final Color bubbleColor;

  /// Over the picture when the cover flies out of it.
  final Color flash;

  /// The height of the quality steps.
  final double quality;

  /// Between them and the timeline.
  final double qualityGap;

  /// From their top to the middle of the line.
  final double qualityLine;

  /// From their top to the names.
  final double qualityWords;

  /// How much of a step is there that is not the chosen one.
  final double qualityDot;

  /// How much of the steps is there while they can not be chosen: a video
  /// without its sound goes as an animation.
  final double qualityOff;

  /// The pointer over the steps.
  final MouseCursor qualityCursor;

  /// The round plate of the sign over a paused picture, across.
  final double badge;

  /// The sign on it.
  final double badgeGlyph;

  /// The plate.
  final Color badgeFill;

  /// The sign.
  final Color badgeColor;

  /// The height of the controls, with the [quality] steps or without.
  double extentOf({required bool hasTimeline, required bool hasQuality}) =>
      (hasTimeline ? track.timeline : 0) +
      (hasTimeline && hasQuality ? qualityGap : 0) +
      (hasQuality ? quality : 0) +
      (hasTimeline || hasQuality ? bottom : 0);

  /// These tokens with the given fields replaced.
  EditorWindowVideoTokens copyWith({
    EdgeInsets? around,
    double? barWidth,
    double? barSide,
    double? barFloor,
    double? bottom,
    EditorVideoTokens? track,
    double? times,
    double? timesGap,
    double? dot,
    double? dotHeld,
    double? dotRise,
    Color? dotColor,
    double? bubble,
    double? bubbleGap,
    double? bubbleLine,
    Color? bubbleColor,
    Color? flash,
    double? quality,
    double? qualityGap,
    double? qualityLine,
    double? qualityWords,
    double? qualityDot,
    double? qualityOff,
    MouseCursor? qualityCursor,
    double? badge,
    double? badgeGlyph,
    Color? badgeFill,
    Color? badgeColor,
  }) => EditorWindowVideoTokens(
    around: around ?? this.around,
    barWidth: barWidth ?? this.barWidth,
    barSide: barSide ?? this.barSide,
    barFloor: barFloor ?? this.barFloor,
    bottom: bottom ?? this.bottom,
    track: track ?? this.track,
    times: times ?? this.times,
    timesGap: timesGap ?? this.timesGap,
    dot: dot ?? this.dot,
    dotHeld: dotHeld ?? this.dotHeld,
    dotRise: dotRise ?? this.dotRise,
    dotColor: dotColor ?? this.dotColor,
    bubble: bubble ?? this.bubble,
    bubbleGap: bubbleGap ?? this.bubbleGap,
    bubbleLine: bubbleLine ?? this.bubbleLine,
    bubbleColor: bubbleColor ?? this.bubbleColor,
    flash: flash ?? this.flash,
    quality: quality ?? this.quality,
    qualityGap: qualityGap ?? this.qualityGap,
    qualityLine: qualityLine ?? this.qualityLine,
    qualityWords: qualityWords ?? this.qualityWords,
    qualityDot: qualityDot ?? this.qualityDot,
    qualityOff: qualityOff ?? this.qualityOff,
    qualityCursor: qualityCursor ?? this.qualityCursor,
    badge: badge ?? this.badge,
    badgeGlyph: badgeGlyph ?? this.badgeGlyph,
    badgeFill: badgeFill ?? this.badgeFill,
    badgeColor: badgeColor ?? this.badgeColor,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorWindowVideoTokens &&
      other.around == around &&
      other.barWidth == barWidth &&
      other.barSide == barSide &&
      other.barFloor == barFloor &&
      other.bottom == bottom &&
      other.track == track &&
      other.times == times &&
      other.timesGap == timesGap &&
      other.dot == dot &&
      other.dotHeld == dotHeld &&
      other.dotRise == dotRise &&
      other.dotColor == dotColor &&
      other.bubble == bubble &&
      other.bubbleGap == bubbleGap &&
      other.bubbleLine == bubbleLine &&
      other.bubbleColor == bubbleColor &&
      other.flash == flash &&
      other.quality == quality &&
      other.qualityGap == qualityGap &&
      other.qualityLine == qualityLine &&
      other.qualityWords == qualityWords &&
      other.qualityDot == qualityDot &&
      other.qualityOff == qualityOff &&
      other.qualityCursor == qualityCursor &&
      other.badge == badge &&
      other.badgeGlyph == badgeGlyph &&
      other.badgeFill == badgeFill &&
      other.badgeColor == badgeColor;

  @override
  int get hashCode => Object.hashAll([
    around,
    barWidth,
    barSide,
    barFloor,
    bottom,
    track,
    times,
    timesGap,
    dot,
    dotHeld,
    dotRise,
    dotColor,
    bubble,
    bubbleGap,
    bubbleLine,
    bubbleColor,
    flash,
    quality,
    qualityGap,
    qualityLine,
    qualityWords,
    qualityDot,
    qualityOff,
    qualityCursor,
    badge,
    badgeGlyph,
    badgeFill,
    badgeColor,
  ]);
}
