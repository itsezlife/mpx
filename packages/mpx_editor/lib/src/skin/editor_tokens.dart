import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/skin/window/window_tokens.dart';

/// The colours and type of the edit surface and its bars, supplied by the
/// host from its own theme.
///
/// Styles merge over the surface's text root, so they need not name a font
/// family.
@immutable
final class EditorTokens {
  /// Creates tokens; the defaults are the preset look.
  const EditorTokens({
    this.background = const Color(0xFF000000),
    this.barFill = const Color(0xCC000000),
    this.barExtent = 48,
    this.foreground = const Color(0xFFFFFFFF),
    this.accent = const Color(0xFF1A9CFF),
    this.onAccent = const Color(0xFFFFFFFF),
    this.prompt = const Color(0xFF242426),
    this.barButton = const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
    this.barCapitals = true,
    this.small = const TextStyle(fontSize: 12),
    this.option = const TextStyle(fontSize: 13),
    this.rowShade = const Color(0x7F000000),
    this.pill = const Color(0xD91F1F1F),
    this.pillEdgeTop = const Color(0x28FFFFFF),
    this.pillEdgeBottom = const Color(0x14FFFFFF),
    this.noticeMargin = 16,
    this.cropMargin = 16,
    this.column = const EditorColumnTokens(),
    this.window = const EditorWindowTokens(),
    this.slider = const EditorSliderTokens(),
    this.wheel = const EditorWheelTokens(),
    this.video = const EditorVideoTokens(),
    this.cropFrame = const CropFrameTokens(),
    this.adjustScene = const AdjustSceneTokens(),
    this.cutoutScene = const CutoutSceneTokens(),
  });

  /// The look in a window.
  static const EditorTokens $Desktop = EditorTokens(
    background: Color(0x00000000),
    barFill: Color(0x56000000),
    barButton: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    barCapitals: false,
    cropMargin: 0,
    cropFrame: CropFrameTokens.$Desktop,
  );

  /// Behind the picture. A colour that is seen through leaves the page under
  /// the editor's route in sight; in the window form it lies over the
  /// [EditorWindowTokens.backdrop], and an opaque one is there in its place.
  final Color background;

  /// The fill of the open tool's bar.
  final Color barFill;

  /// The height of the bars.
  final double barExtent;

  /// Glyphs and words on the bars.
  final Color foreground;

  /// The button that accepts, a tool that is on, a tool with changes.
  final Color accent;

  /// On a button filled with [accent].
  final Color onAccent;

  /// The fill of prompts and notices.
  final Color prompt;

  /// The words on the bars' buttons; the colour is [foreground] or [accent].
  final TextStyle barButton;

  /// Whether the words that leave a tool are in capitals. Turn it off for a
  /// language whose capitals depend on more than the letter.
  final bool barCapitals;

  /// The names beside the sliders and under the round choices.
  final TextStyle small;

  /// The words under a glyph.
  final TextStyle option;

  /// What the row of tools ends in at the bottom, so that it is seen over a
  /// light picture; it begins with nothing.
  final Color rowShade;

  /// The fill of the pill the tools are in.
  final Color pill;

  /// The pill's hairline at its top.
  final Color pillEdgeTop;

  /// And at its bottom.
  final Color pillEdgeBottom;

  /// Kept free around a notice.
  final double noticeMargin;

  /// Kept free around the crop's frame, so that its corner marks and the
  /// touches on them have room.
  final double cropMargin;

  /// The column beside the picture in a wide window.
  final EditorColumnTokens column;

  /// The window form.
  final EditorWindowTokens window;

  /// The sliders.
  final EditorSliderTokens slider;

  /// The wheel that turns the crop.
  final EditorWheelTokens wheel;

  /// The timeline of a video and the buttons above it.
  final EditorVideoTokens video;

  /// The frame of the crop.
  final CropFrameTokens cropFrame;

  /// The region of the blur and the curves over the picture.
  final AdjustSceneTokens adjustScene;

  /// The objects that can be cut out, and the brush of the mask.
  final CutoutSceneTokens cutoutScene;

  /// These tokens with the given fields replaced.
  EditorTokens copyWith({
    Color? background,
    Color? barFill,
    double? barExtent,
    Color? foreground,
    Color? accent,
    Color? onAccent,
    Color? prompt,
    TextStyle? barButton,
    bool? barCapitals,
    TextStyle? small,
    TextStyle? option,
    Color? rowShade,
    Color? pill,
    Color? pillEdgeTop,
    Color? pillEdgeBottom,
    double? noticeMargin,
    double? cropMargin,
    EditorColumnTokens? column,
    EditorWindowTokens? window,
    EditorSliderTokens? slider,
    EditorWheelTokens? wheel,
    EditorVideoTokens? video,
    CropFrameTokens? cropFrame,
    AdjustSceneTokens? adjustScene,
    CutoutSceneTokens? cutoutScene,
  }) => EditorTokens(
    background: background ?? this.background,
    barFill: barFill ?? this.barFill,
    barExtent: barExtent ?? this.barExtent,
    foreground: foreground ?? this.foreground,
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    prompt: prompt ?? this.prompt,
    barButton: barButton ?? this.barButton,
    barCapitals: barCapitals ?? this.barCapitals,
    small: small ?? this.small,
    option: option ?? this.option,
    rowShade: rowShade ?? this.rowShade,
    pill: pill ?? this.pill,
    pillEdgeTop: pillEdgeTop ?? this.pillEdgeTop,
    pillEdgeBottom: pillEdgeBottom ?? this.pillEdgeBottom,
    noticeMargin: noticeMargin ?? this.noticeMargin,
    cropMargin: cropMargin ?? this.cropMargin,
    column: column ?? this.column,
    window: window ?? this.window,
    slider: slider ?? this.slider,
    wheel: wheel ?? this.wheel,
    video: video ?? this.video,
    cropFrame: cropFrame ?? this.cropFrame,
    adjustScene: adjustScene ?? this.adjustScene,
    cutoutScene: cutoutScene ?? this.cutoutScene,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorTokens &&
      other.background == background &&
      other.barFill == barFill &&
      other.barExtent == barExtent &&
      other.foreground == foreground &&
      other.accent == accent &&
      other.onAccent == onAccent &&
      other.prompt == prompt &&
      other.barButton == barButton &&
      other.barCapitals == barCapitals &&
      other.small == small &&
      other.option == option &&
      other.rowShade == rowShade &&
      other.pill == pill &&
      other.pillEdgeTop == pillEdgeTop &&
      other.pillEdgeBottom == pillEdgeBottom &&
      other.noticeMargin == noticeMargin &&
      other.cropMargin == cropMargin &&
      other.column == column &&
      other.window == window &&
      other.slider == slider &&
      other.wheel == wheel &&
      other.video == video &&
      other.cropFrame == cropFrame &&
      other.adjustScene == adjustScene &&
      other.cutoutScene == cutoutScene;

  @override
  int get hashCode => Object.hashAll([
    background,
    barFill,
    barExtent,
    foreground,
    accent,
    onAccent,
    prompt,
    barButton,
    barCapitals,
    small,
    option,
    rowShade,
    pill,
    pillEdgeTop,
    pillEdgeBottom,
    noticeMargin,
    cropMargin,
    column,
    window,
    slider,
    wheel,
    video,
    cropFrame,
    adjustScene,
    cutoutScene,
  ]);
}

/// The look of the column that has the controls in a wide window.
@immutable
final class EditorColumnTokens {
  /// Creates tokens; the defaults are the preset look.
  const EditorColumnTokens({
    this.width = 360,
    this.plate = const Color(0xFF212121),
    this.side = 16,
    this.margin = 8,
    this.title = const TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.bold,
      color: Color(0x99FFFFFF),
    ),
    this.cell = const Color(0x0FFFFFFF),
    this.chosen = const Color(0x24FFFFFF),
    this.cellExtent = 40,
    this.cellRadius = 10,
    this.edge = 8,
    this.button = 44,
    this.mainButton = 52,
  });

  /// Its width.
  final double width;

  /// Behind it; opaque.
  final Color plate;

  /// The room at its sides.
  final double side;

  /// Over the tools at its top and under its foot.
  final double margin;

  /// The names of its parts.
  final TextStyle title;

  /// The plate of a choice.
  final Color cell;

  /// The plate of the choice that is chosen, and of the open tool.
  final Color chosen;

  /// The height of a choice, more with a larger text.
  final double cellExtent;

  /// The radius of its corners.
  final double cellRadius;

  /// Beside the tools at its top and the buttons at its foot.
  final double edge;

  /// The height of those, and the width of the ones at the foot.
  final double button;

  /// The width of the one that finishes the edit.
  final double mainButton;

  /// These tokens with the given fields replaced.
  EditorColumnTokens copyWith({
    double? width,
    Color? plate,
    double? side,
    double? margin,
    TextStyle? title,
    Color? cell,
    Color? chosen,
    double? cellExtent,
    double? cellRadius,
    double? edge,
    double? button,
    double? mainButton,
  }) => EditorColumnTokens(
    width: width ?? this.width,
    plate: plate ?? this.plate,
    side: side ?? this.side,
    margin: margin ?? this.margin,
    title: title ?? this.title,
    cell: cell ?? this.cell,
    chosen: chosen ?? this.chosen,
    cellExtent: cellExtent ?? this.cellExtent,
    cellRadius: cellRadius ?? this.cellRadius,
    edge: edge ?? this.edge,
    button: button ?? this.button,
    mainButton: mainButton ?? this.mainButton,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorColumnTokens &&
      other.width == width &&
      other.plate == plate &&
      other.side == side &&
      other.margin == margin &&
      other.title == title &&
      other.cell == cell &&
      other.chosen == chosen &&
      other.cellExtent == cellExtent &&
      other.cellRadius == cellRadius &&
      other.edge == edge &&
      other.button == button &&
      other.mainButton == mainButton;

  @override
  int get hashCode => Object.hash(
    width,
    plate,
    side,
    margin,
    title,
    cell,
    chosen,
    cellExtent,
    cellRadius,
    edge,
    button,
    mainButton,
  );
}

/// The look of a slider in a row with its name.
@immutable
final class EditorSliderTokens {
  /// Creates tokens; the defaults are the preset look.
  const EditorSliderTokens({
    this.extent = 40,
    this.name = 80,
    this.gap = 16,
    this.end = 24,
    this.number = 40,
    this.thumb = 16,
    this.line = 2,
    this.track = const Color(0xFF4D4D4D),
    this.active = const Color(0xFFFFFFFF),
  });

  /// The height of a row.
  final double extent;

  /// The width of the name, more with a larger text.
  final double name;

  /// Between the name and the slider.
  final double gap;

  /// After the slider.
  final double end;

  /// The width of a number that stands beside the slider, where it does not
  /// take the place of the name.
  final double number;

  /// The thumb's diameter, and the height of the mark at 0 in the middle.
  final double thumb;

  /// How thick the line is.
  final double line;

  /// The line.
  final Color track;

  /// The part of it from 0 to the thumb, the mark and the thumb.
  final Color active;

  /// These tokens with the given fields replaced.
  EditorSliderTokens copyWith({
    double? extent,
    double? name,
    double? gap,
    double? end,
    double? number,
    double? thumb,
    double? line,
    Color? track,
    Color? active,
  }) => EditorSliderTokens(
    extent: extent ?? this.extent,
    name: name ?? this.name,
    gap: gap ?? this.gap,
    end: end ?? this.end,
    number: number ?? this.number,
    thumb: thumb ?? this.thumb,
    line: line ?? this.line,
    track: track ?? this.track,
    active: active ?? this.active,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorSliderTokens &&
      other.extent == extent &&
      other.name == name &&
      other.gap == gap &&
      other.end == end &&
      other.number == number &&
      other.thumb == thumb &&
      other.line == line &&
      other.track == track &&
      other.active == active;

  @override
  int get hashCode =>
      Object.hash(extent, name, gap, end, number, thumb, line, track, active);
}

/// The look of the wheel that turns the crop.
@immutable
final class EditorWheelTokens {
  /// Creates tokens; the defaults are the preset look.
  const EditorWheelTokens({
    this.extent = 64,
    this.maxWidth = 400,
    this.side = 70,
    this.tick = const Color(0xFFFFFFFF),
    this.active = const Color(0xFF51BDF3),
    this.tickSize = const Size(2 / 3, 12),
    this.zeroSize = const Size(4 / 3, 16),
    this.needleSize = const Size(2.5, 22),
    this.label = const TextStyle(fontSize: 14),
    this.labelBaseline = 14,
  });

  /// Its height.
  final double extent;

  /// The most it takes of a wide surface, with its buttons.
  final double maxWidth;

  /// The width of the button on each side.
  final double side;

  /// The ticks and the number.
  final Color tick;

  /// The needle, and the ticks between it and 0.
  final Color active;

  /// A tick.
  final Size tickSize;

  /// The tick at 0.
  final Size zeroSize;

  /// The needle.
  final Size needleSize;

  /// The number over the needle; the colour is [tick].
  final TextStyle label;

  /// From the top to the line the number stands on.
  final double labelBaseline;

  /// These tokens with the given fields replaced.
  EditorWheelTokens copyWith({
    double? extent,
    double? maxWidth,
    double? side,
    Color? tick,
    Color? active,
    Size? tickSize,
    Size? zeroSize,
    Size? needleSize,
    TextStyle? label,
    double? labelBaseline,
  }) => EditorWheelTokens(
    extent: extent ?? this.extent,
    maxWidth: maxWidth ?? this.maxWidth,
    side: side ?? this.side,
    tick: tick ?? this.tick,
    active: active ?? this.active,
    tickSize: tickSize ?? this.tickSize,
    zeroSize: zeroSize ?? this.zeroSize,
    needleSize: needleSize ?? this.needleSize,
    label: label ?? this.label,
    labelBaseline: labelBaseline ?? this.labelBaseline,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorWheelTokens &&
      other.extent == extent &&
      other.maxWidth == maxWidth &&
      other.side == side &&
      other.tick == tick &&
      other.active == active &&
      other.tickSize == tickSize &&
      other.zeroSize == zeroSize &&
      other.needleSize == needleSize &&
      other.label == label &&
      other.labelBaseline == labelBaseline;

  @override
  int get hashCode => Object.hash(
    extent,
    maxWidth,
    side,
    tick,
    active,
    tickSize,
    zeroSize,
    needleSize,
    label,
    labelBaseline,
  );
}

/// The look of a video's quick controls: a row of buttons over a timeline.
@immutable
final class EditorVideoTokens {
  /// Creates tokens; the defaults are the preset look.
  const EditorVideoTokens({
    this.row = 40,
    this.button = 32,
    this.pill = 28,
    this.side = 12,
    this.strip = 38,
    this.top = 6,
    this.bottom = 10,
    this.radius = 6,
    this.handle = 10,
    this.edge = 2,
    this.grip = const Size(2, 10),
    this.playhead = const Size(3, 46),
    this.empty = const Color(0x4D000000),
    this.cut = const Color(0x4D000000),
    this.frame = const Color(0xFFFFFFFF),
    this.gripColor = const Color(0xFF000000),
    this.playheadShade = const Color(0x26000000),
    this.playheadLine = 2 / 3,
    this.keepsPlayhead = false,
    this.framesUnderHandles = true,
    this.cursor = MouseCursor.defer,
    this.fill = const Color(0x7F000000),
    this.word = const TextStyle(fontSize: 14, color: Color(0xFFCDCDCD)),
    this.stepRest = const Color(0x66FFFFFF),
    this.stepActive = const Color(0xFF53AEEF),
    this.stepSide = 18,
    this.stepWords = 24,
    this.stepDot = 4,
    this.stepChosen = 6,
    this.stepGap = 2,
    this.stepLine = 3,
  });

  /// The height of the row of buttons.
  final double row;

  /// The round plate of a sign in the row.
  final double button;

  /// The height of a word's plate in the row.
  final double pill;

  /// Beside the row and the strip.
  final double side;

  /// The height of the strip of frames.
  final double strip;

  /// Above the strip.
  final double top;

  /// Under it.
  final double bottom;

  /// The corners of the strip and of the frame around what is kept.
  final double radius;

  /// The width of a trim handle, which stands beside the time it cuts at.
  final double handle;

  /// How thick the frame is above and below what is kept.
  final double edge;

  /// The mark on a trim handle.
  final Size grip;

  /// The play handle.
  final Size playhead;

  /// The strip where no frame is read yet.
  final Color empty;

  /// Over the frames that are cut away.
  final Color cut;

  /// The frame around what is kept, its handles and the play handle.
  final Color frame;

  /// The marks on the trim handles.
  final Color gripColor;

  /// Around the play handle.
  final Color playheadShade;

  /// How thick [playheadShade] is.
  final double playheadLine;

  /// Whether the play handle stays, where it stood, while an end or what is
  /// kept is held, and always lies whole inside what is kept. Else it goes for
  /// as long, and may lie over the edge.
  final bool keepsPlayhead;

  /// Whether the first and the last frame go on under the handles beside them.
  final bool framesUnderHandles;

  /// The pointer over the timeline.
  final MouseCursor cursor;

  /// The plates of the buttons.
  final Color fill;

  /// The words over the quality steps.
  final TextStyle word;

  /// The quality steps that are not reached.
  final Color stepRest;

  /// The quality steps up to the chosen one.
  final Color stepActive;

  /// Beside the first quality step and the last.
  final double stepSide;

  /// The height of the words over the steps.
  final double stepWords;

  /// The radius of a step.
  final double stepDot;

  /// The radius of the chosen one.
  final double stepChosen;

  /// Between a step and the line to the next one.
  final double stepGap;

  /// How thick that line is.
  final double stepLine;

  /// The height of the timeline.
  double get timeline => top + strip + bottom;

  /// The height of all of it.
  double get extent => row + timeline;

  /// These tokens with the given fields replaced.
  EditorVideoTokens copyWith({
    double? row,
    double? button,
    double? pill,
    double? side,
    double? strip,
    double? top,
    double? bottom,
    double? radius,
    double? handle,
    double? edge,
    Size? grip,
    Size? playhead,
    Color? empty,
    Color? cut,
    Color? frame,
    Color? gripColor,
    Color? playheadShade,
    double? playheadLine,
    bool? keepsPlayhead,
    bool? framesUnderHandles,
    MouseCursor? cursor,
    Color? fill,
    TextStyle? word,
    Color? stepRest,
    Color? stepActive,
    double? stepSide,
    double? stepWords,
    double? stepDot,
    double? stepChosen,
    double? stepGap,
    double? stepLine,
  }) => EditorVideoTokens(
    row: row ?? this.row,
    button: button ?? this.button,
    pill: pill ?? this.pill,
    side: side ?? this.side,
    strip: strip ?? this.strip,
    top: top ?? this.top,
    bottom: bottom ?? this.bottom,
    radius: radius ?? this.radius,
    handle: handle ?? this.handle,
    edge: edge ?? this.edge,
    grip: grip ?? this.grip,
    playhead: playhead ?? this.playhead,
    empty: empty ?? this.empty,
    cut: cut ?? this.cut,
    frame: frame ?? this.frame,
    gripColor: gripColor ?? this.gripColor,
    playheadShade: playheadShade ?? this.playheadShade,
    playheadLine: playheadLine ?? this.playheadLine,
    keepsPlayhead: keepsPlayhead ?? this.keepsPlayhead,
    framesUnderHandles: framesUnderHandles ?? this.framesUnderHandles,
    cursor: cursor ?? this.cursor,
    fill: fill ?? this.fill,
    word: word ?? this.word,
    stepRest: stepRest ?? this.stepRest,
    stepActive: stepActive ?? this.stepActive,
    stepSide: stepSide ?? this.stepSide,
    stepWords: stepWords ?? this.stepWords,
    stepDot: stepDot ?? this.stepDot,
    stepChosen: stepChosen ?? this.stepChosen,
    stepGap: stepGap ?? this.stepGap,
    stepLine: stepLine ?? this.stepLine,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorVideoTokens &&
      other.row == row &&
      other.button == button &&
      other.pill == pill &&
      other.side == side &&
      other.strip == strip &&
      other.top == top &&
      other.bottom == bottom &&
      other.radius == radius &&
      other.handle == handle &&
      other.edge == edge &&
      other.grip == grip &&
      other.playhead == playhead &&
      other.empty == empty &&
      other.cut == cut &&
      other.frame == frame &&
      other.gripColor == gripColor &&
      other.playheadShade == playheadShade &&
      other.playheadLine == playheadLine &&
      other.keepsPlayhead == keepsPlayhead &&
      other.framesUnderHandles == framesUnderHandles &&
      other.cursor == cursor &&
      other.fill == fill &&
      other.word == word &&
      other.stepRest == stepRest &&
      other.stepActive == stepActive &&
      other.stepSide == stepSide &&
      other.stepWords == stepWords &&
      other.stepDot == stepDot &&
      other.stepChosen == stepChosen &&
      other.stepGap == stepGap &&
      other.stepLine == stepLine;

  @override
  int get hashCode => Object.hashAll([
    row,
    button,
    pill,
    side,
    strip,
    top,
    bottom,
    radius,
    handle,
    edge,
    grip,
    playhead,
    empty,
    cut,
    frame,
    gripColor,
    playheadShade,
    playheadLine,
    keepsPlayhead,
    framesUnderHandles,
    cursor,
    fill,
    word,
    stepRest,
    stepActive,
    stepSide,
    stepWords,
    stepDot,
    stepChosen,
    stepGap,
    stepLine,
  ]);
}
