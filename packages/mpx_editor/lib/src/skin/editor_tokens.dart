import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:mpx_editor/src/render/render.dart';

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
    this.column = const EditorColumnTokens(),
    this.slider = const EditorSliderTokens(),
    this.wheel = const EditorWheelTokens(),
    this.cropFrame = const CropFrameTokens(),
    this.adjustScene = const AdjustSceneTokens(),
    this.cutoutScene = const CutoutSceneTokens(),
  });

  /// Behind the picture.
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

  /// The column beside the picture in a wide window.
  final EditorColumnTokens column;

  /// The sliders.
  final EditorSliderTokens slider;

  /// The wheel that turns the crop.
  final EditorWheelTokens wheel;

  /// The frame of the crop.
  final CropFrameTokens cropFrame;

  /// The region of the blur and the curves over the picture.
  final AdjustSceneTokens adjustScene;

  /// The objects that can be cut out, and the brush of the mask.
  final CutoutSceneTokens cutoutScene;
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
}
