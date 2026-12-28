import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/paint/paint.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';
import 'package:mpx_editor/src/skin/menu/editor_menu_policy.dart';
import 'package:mpx_editor/src/skin/menu/editor_popover.dart';

/// The look of drawing, texts and stickers.
@immutable
final class EditorDrawLook {
  /// Creates a look; the defaults are the preset one.
  const EditorDrawLook({
    this.tokens = const EditorDrawTokens(),
    this.labels = const EditorDrawLabels(),
    this.glyphs = const EditorDrawGlyphs(),
    this.marks = const CanvasMarkTokens(),
    this.popover = const EditorPopoverTokens(),
    this.menu,
  });

  /// The look in a window.
  static const EditorDrawLook $Desktop = EditorDrawLook(
    tokens: EditorDrawTokens.$Desktop,
    marks: CanvasMarkTokens.$Desktop,
    popover: EditorPopoverTokens.$Desktop,
    glyphs: EditorDrawGlyphs.$Desktop,
  );

  /// The colours, the measures and the movements of the controls.
  final EditorDrawTokens tokens;

  /// The words.
  final EditorDrawLabels labels;

  /// The signs.
  final EditorDrawGlyphs glyphs;

  /// What is around the selected entity or shape.
  final CanvasMarkTokens marks;

  /// The menus and the colours.
  final EditorPopoverTokens popover;

  /// How the menus behave; null for the platform's preset.
  final EditorMenuPolicy? menu;

  /// This look with the given fields replaced.
  EditorDrawLook copyWith({
    EditorDrawTokens? tokens,
    EditorDrawLabels? labels,
    EditorDrawGlyphs? glyphs,
    CanvasMarkTokens? marks,
    EditorPopoverTokens? popover,
    EditorMenuPolicy? Function()? menu,
  }) => EditorDrawLook(
    tokens: tokens ?? this.tokens,
    labels: labels ?? this.labels,
    glyphs: glyphs ?? this.glyphs,
    marks: marks ?? this.marks,
    popover: popover ?? this.popover,
    menu: menu == null ? this.menu : menu(),
  );
}

/// The colours, the measures and the movements of the drawing controls.
@immutable
final class EditorDrawTokens {
  /// Creates tokens; the defaults are the preset look.
  const EditorDrawTokens({
    this.pill = const Color(0xFF191919),
    this.pillExtent = 48,
    this.pillRadius = 32,
    this.margin = 8,
    this.maxWidth = 440,
    this.foreground = const Color(0xFFFFFFFF),
    this.chosen = const Color(0x30FFFFFF),
    this.chosenRadius = 20,
    this.chosenLeast = 0,
    this.cell = double.infinity,
    this.glyph = 24,
    this.word = const TextStyle(fontSize: 14, height: 1.3),
    this.topShade = const Color(0x80000000),
    this.dimmed = 0.6,
    this.chooses = const Duration(milliseconds: 250),
    this.changes = const Duration(milliseconds: 300),
    this.curve = Curves.ease,
    this.sizeTrack = const Color(0x40FFFFFF),
    this.sizeKnob = const Color(0xFFFFFFFF),
    this.sizeShadow = const Color(0x50000000),
    this.sizeShare = 0.3,
    this.sizeWidth = 32,
    this.sizeOpens = const Duration(milliseconds: 200),
    this.sizeLeast = 72,
    this.sizeRest = 3,
    this.sizeTop = 16,
    this.sizeBottom = 3,
    this.sizeRestKnob = 12,
    this.sizeLeastKnob = 4.5,
    this.fades = const Duration(milliseconds: 150),
    this.fadesCurve = Curves.linear,
  });

  /// The look in a window.
  static const EditorDrawTokens $Desktop = EditorDrawTokens(
    chosen: Color(0x59FFFFFF),
    chosenRadius: 15,
    chosenLeast: 1,
    cell: 38,
    glyph: 20,
    chooses: Duration(milliseconds: 120),
    curve: Curves.easeOutCirc,
    fades: Duration(milliseconds: 140),
    fadesCurve: Curves.easeOutCirc,
  );

  /// The fill of the pill the controls are in.
  final Color pill;

  /// Its height.
  final double pillExtent;

  /// The radius of its corners.
  final double pillRadius;

  /// Around it.
  final double margin;

  /// The widest it gets.
  final double maxWidth;

  /// The glyphs and the words.
  final Color foreground;

  /// Behind the chosen brush.
  final Color chosen;

  /// The radius of that mark, less where there is no room.
  final double chosenRadius;

  /// How large the mark is half of the way to the next brush, as a share of
  /// its size; with 1 it only slides.
  final double chosenLeast;

  /// The widest a brush's place gets; the brushes are in the middle then.
  final double cell;

  /// The side of a glyph.
  final double glyph;

  /// The words in the pill.
  final TextStyle word;

  /// What the top of the surface begins in, so that undo is seen over a light
  /// picture; it ends in nothing.
  final Color topShade;

  /// How much is seen of what can do nothing now.
  final double dimmed;

  /// How long the mark takes to the next brush.
  final Duration chooses;

  /// How long the panel's tabs and the choice of a size take to change. One row
  /// gives way to another as `EditorMotion.drawRow` says.
  final Duration changes;

  /// The curve of both.
  final Curve curve;

  /// The line of the size control.
  final Color sizeTrack;

  /// Its knob, and the size shown over the picture.
  final Color sizeKnob;

  /// Around both.
  final Color sizeShadow;

  /// Its height, as a share of the surface's.
  final double sizeShare;

  /// How far from the edge it takes fingers.
  final double sizeWidth;

  /// How long it takes to open under a finger.
  final Duration sizeOpens;

  /// Lower than this it is no use, and is not there.
  final double sizeLeast;

  /// Half the width of the line at rest.
  final double sizeRest;

  /// Half its width when it is open, at the top.
  final double sizeTop;

  /// And at the bottom.
  final double sizeBottom;

  /// The radius of the knob at rest.
  final double sizeRestKnob;

  /// Its radius at the least size when the line is open; at the largest it is
  /// [sizeTop].
  final double sizeLeastKnob;

  /// How long a colour takes to change, and what can be used or not to show
  /// that.
  final Duration fades;

  /// The curve of a colour that changes.
  final Curve fadesCurve;

  /// These tokens with the given fields replaced.
  EditorDrawTokens copyWith({
    Color? pill,
    double? pillExtent,
    double? pillRadius,
    double? margin,
    double? maxWidth,
    Color? foreground,
    Color? chosen,
    double? chosenRadius,
    double? chosenLeast,
    double? cell,
    double? glyph,
    TextStyle? word,
    Color? topShade,
    double? dimmed,
    Duration? chooses,
    Duration? changes,
    Curve? curve,
    Color? sizeTrack,
    Color? sizeKnob,
    Color? sizeShadow,
    double? sizeShare,
    double? sizeWidth,
    Duration? sizeOpens,
    double? sizeLeast,
    double? sizeRest,
    double? sizeTop,
    double? sizeBottom,
    double? sizeRestKnob,
    double? sizeLeastKnob,
    Duration? fades,
    Curve? fadesCurve,
  }) => EditorDrawTokens(
    pill: pill ?? this.pill,
    pillExtent: pillExtent ?? this.pillExtent,
    pillRadius: pillRadius ?? this.pillRadius,
    margin: margin ?? this.margin,
    maxWidth: maxWidth ?? this.maxWidth,
    foreground: foreground ?? this.foreground,
    chosen: chosen ?? this.chosen,
    chosenRadius: chosenRadius ?? this.chosenRadius,
    chosenLeast: chosenLeast ?? this.chosenLeast,
    cell: cell ?? this.cell,
    glyph: glyph ?? this.glyph,
    word: word ?? this.word,
    topShade: topShade ?? this.topShade,
    dimmed: dimmed ?? this.dimmed,
    chooses: chooses ?? this.chooses,
    changes: changes ?? this.changes,
    curve: curve ?? this.curve,
    sizeTrack: sizeTrack ?? this.sizeTrack,
    sizeKnob: sizeKnob ?? this.sizeKnob,
    sizeShadow: sizeShadow ?? this.sizeShadow,
    sizeShare: sizeShare ?? this.sizeShare,
    sizeWidth: sizeWidth ?? this.sizeWidth,
    sizeOpens: sizeOpens ?? this.sizeOpens,
    sizeLeast: sizeLeast ?? this.sizeLeast,
    sizeRest: sizeRest ?? this.sizeRest,
    sizeTop: sizeTop ?? this.sizeTop,
    sizeBottom: sizeBottom ?? this.sizeBottom,
    sizeRestKnob: sizeRestKnob ?? this.sizeRestKnob,
    sizeLeastKnob: sizeLeastKnob ?? this.sizeLeastKnob,
    fades: fades ?? this.fades,
    fadesCurve: fadesCurve ?? this.fadesCurve,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorDrawTokens &&
      other.pill == pill &&
      other.pillExtent == pillExtent &&
      other.pillRadius == pillRadius &&
      other.margin == margin &&
      other.maxWidth == maxWidth &&
      other.foreground == foreground &&
      other.chosen == chosen &&
      other.chosenRadius == chosenRadius &&
      other.chosenLeast == chosenLeast &&
      other.cell == cell &&
      other.glyph == glyph &&
      other.word == word &&
      other.topShade == topShade &&
      other.dimmed == dimmed &&
      other.chooses == chooses &&
      other.changes == changes &&
      other.curve == curve &&
      other.sizeTrack == sizeTrack &&
      other.sizeKnob == sizeKnob &&
      other.sizeShadow == sizeShadow &&
      other.sizeShare == sizeShare &&
      other.sizeWidth == sizeWidth &&
      other.sizeOpens == sizeOpens &&
      other.sizeLeast == sizeLeast &&
      other.sizeRest == sizeRest &&
      other.sizeTop == sizeTop &&
      other.sizeBottom == sizeBottom &&
      other.sizeRestKnob == sizeRestKnob &&
      other.sizeLeastKnob == sizeLeastKnob &&
      other.fades == fades &&
      other.fadesCurve == fadesCurve;

  @override
  int get hashCode => Object.hashAll([
    pill,
    pillExtent,
    pillRadius,
    margin,
    maxWidth,
    foreground,
    chosen,
    chosenRadius,
    chosenLeast,
    cell,
    glyph,
    word,
    topShade,
    dimmed,
    chooses,
    changes,
    curve,
    sizeTrack,
    sizeKnob,
    sizeShadow,
    sizeShare,
    sizeWidth,
    sizeOpens,
    sizeLeast,
    sizeRest,
    sizeTop,
    sizeBottom,
    sizeRestKnob,
    sizeLeastKnob,
    fades,
    fadesCurve,
  ]);
}

/// The words of drawing, texts and stickers, shown and read by screen
/// readers; the host's own language replaces the English defaults.
@immutable
final class EditorDrawLabels {
  /// Creates the words.
  const EditorDrawLabels({
    this.pen = 'Pen',
    this.marker = 'Marker',
    this.neon = 'Neon',
    this.arrowBrush = 'Arrow brush',
    this.eraser = 'Eraser',
    this.blur = 'Blur',
    this.size = 'Size',
    this.colour = 'Colour',
    this.clear = 'Clear drawing',
    this.clearText = 'Clear',
    this.addShape = 'Add a shape',
    this.rectangle = 'Rectangle',
    this.ellipse = 'Circle',
    this.star = 'Star',
    this.bubble = 'Bubble',
    this.arrow = 'Arrow',
    this.filled = 'Filled',
    this.addText = 'Add text',
    this.emoji = 'Emoji',
    this.keyboard = 'Keyboard',
    this.textHint = 'Add text',
    this.style = 'Style',
    this.styleFilled = 'Filled',
    this.styleSemi = 'Semi-transparent',
    this.styleFramed = 'Framed',
    this.stylePlain = 'Plain',
    this.typeface = 'Font',
    this.typefaces = const {
      TypefaceKey('default'): 'Default',
      TypefaceKey('italic'): 'Italic',
      TypefaceKey('serif'): 'Serif',
      TypefaceKey('condensed'): 'Condensed',
      TypefaceKey('mono'): 'Monospace',
      TypefaceKey('hand'): 'Handwriting',
    },
    this.align = 'Alignment',
    this.alignStart = 'Start',
    this.alignCenter = 'Centre',
    this.alignEnd = 'End',
    this.sticker = 'Sticker',
    this.photo = 'Photo',
    this.menu = 'Actions',
    this.back = 'Back',
    this.delete = 'Delete',
    this.edit = 'Edit',
    this.flip = 'Flip',
    this.bringForward = 'Move forward',
    this.duplicate = 'Duplicate',
  });

  // --- Brushes ---

  /// [PaintBrush.pen].
  final String pen;

  /// [PaintBrush.marker].
  final String marker;

  /// [PaintBrush.neon].
  final String neon;

  /// [PaintBrush.arrow].
  final String arrowBrush;

  /// [PaintBrush.eraser].
  final String eraser;

  /// [PaintBrush.blur].
  final String blur;

  /// How thick the brush is, or how large the text.
  final String size;

  /// Opens the colours.
  final String colour;

  /// Takes all strokes and shapes away.
  final String clear;

  /// Takes the text that is typed away. Where the policy drops what was
  /// typed instead, the button says the editor's Cancel.
  final String clearText;

  // --- Shapes ---

  /// Opens the shapes.
  final String addShape;

  /// [PaintShapeKind.rectangle].
  final String rectangle;

  /// [PaintShapeKind.ellipse].
  final String ellipse;

  /// [PaintShapeKind.star].
  final String star;

  /// [PaintShapeKind.bubble].
  final String bubble;

  /// [PaintShapeKind.arrow].
  final String arrow;

  /// Whether shapes are filled.
  final String filled;

  // --- Texts ---

  /// Adds a text.
  final String addText;

  /// Opens the host's emoji for a text.
  final String emoji;

  /// Goes back from them to the keyboard.
  final String keyboard;

  /// In a text that is still empty.
  final String textHint;

  /// What is behind a text's letters.
  final String style;

  /// [EntityTextStyle.filled].
  final String styleFilled;

  /// [EntityTextStyle.semi].
  final String styleSemi;

  /// [EntityTextStyle.framed].
  final String styleFramed;

  /// [EntityTextStyle.plain].
  final String stylePlain;

  /// The letters of a text.
  final String typeface;

  /// The names of the typefaces; a host that brings its own names them here.
  final Map<TypefaceKey, String> typefaces;

  /// Where the lines of a text begin.
  final String align;

  /// [EntityTextAlign.start].
  final String alignStart;

  /// [EntityTextAlign.center].
  final String alignCenter;

  /// [EntityTextAlign.end].
  final String alignEnd;

  // --- Stickers ---

  /// Asks for a sticker.
  final String sticker;

  /// Asks for a photo.
  final String photo;

  // --- The menu ---

  /// The menu of what is selected, for screen readers.
  final String menu;

  /// Out of a part of a menu.
  final String back;

  /// Takes the entity or the shape away.
  final String delete;

  /// Types into a text again.
  final String edit;

  /// Mirrors a sticker.
  final String flip;

  /// Puts an entity over the others.
  final String bringForward;

  /// Makes another one like it.
  final String duplicate;

  /// The name of [brush].
  String nameOfBrush(PaintBrush brush) => switch (brush) {
    PaintBrush.pen => pen,
    PaintBrush.marker => marker,
    PaintBrush.neon => neon,
    PaintBrush.arrow => arrowBrush,
    PaintBrush.eraser => eraser,
    PaintBrush.blur => blur,
  };

  /// The name of a shape of [kind].
  String nameOfShape(PaintShapeKind kind) => switch (kind) {
    PaintShapeKind.rectangle => rectangle,
    PaintShapeKind.ellipse => ellipse,
    PaintShapeKind.star => star,
    PaintShapeKind.bubble => bubble,
    PaintShapeKind.arrow => arrow,
  };

  /// The name of [style].
  String nameOfStyle(EntityTextStyle style) => switch (style) {
    EntityTextStyle.filled => styleFilled,
    EntityTextStyle.semi => styleSemi,
    EntityTextStyle.framed => styleFramed,
    EntityTextStyle.plain => stylePlain,
  };

  /// The name of [align].
  String nameOfAlign(EntityTextAlign align) => switch (align) {
    EntityTextAlign.start => alignStart,
    EntityTextAlign.center => alignCenter,
    EntityTextAlign.end => alignEnd,
  };

  /// The name of the typeface [key], the one at [index] of all: a number when
  /// the host did not name it.
  String nameOfTypeface(TypefaceKey key, {required int index}) =>
      typefaces[key] ?? '$typeface ${index + 1}';

  /// The name of [command] in the menu.
  String nameOfCommand(EntityCommand command) => switch (command) {
    EntityCommand.delete => delete,
    EntityCommand.edit => edit,
    EntityCommand.flip => flip,
    EntityCommand.bringForward => bringForward,
    EntityCommand.duplicate => duplicate,
    EntityCommand.style => style,
    EntityCommand.typeface => typeface,
    EntityCommand.align => align,
  };

  /// These words with the given fields replaced.
  EditorDrawLabels copyWith({
    String? pen,
    String? marker,
    String? neon,
    String? arrowBrush,
    String? eraser,
    String? blur,
    String? size,
    String? colour,
    String? clear,
    String? clearText,
    String? addShape,
    String? rectangle,
    String? ellipse,
    String? star,
    String? bubble,
    String? arrow,
    String? filled,
    String? addText,
    String? emoji,
    String? keyboard,
    String? textHint,
    String? style,
    String? styleFilled,
    String? styleSemi,
    String? styleFramed,
    String? stylePlain,
    String? typeface,
    Map<TypefaceKey, String>? typefaces,
    String? align,
    String? alignStart,
    String? alignCenter,
    String? alignEnd,
    String? sticker,
    String? photo,
    String? menu,
    String? back,
    String? delete,
    String? edit,
    String? flip,
    String? bringForward,
    String? duplicate,
  }) => EditorDrawLabels(
    pen: pen ?? this.pen,
    marker: marker ?? this.marker,
    neon: neon ?? this.neon,
    arrowBrush: arrowBrush ?? this.arrowBrush,
    eraser: eraser ?? this.eraser,
    blur: blur ?? this.blur,
    size: size ?? this.size,
    colour: colour ?? this.colour,
    clear: clear ?? this.clear,
    clearText: clearText ?? this.clearText,
    addShape: addShape ?? this.addShape,
    rectangle: rectangle ?? this.rectangle,
    ellipse: ellipse ?? this.ellipse,
    star: star ?? this.star,
    bubble: bubble ?? this.bubble,
    arrow: arrow ?? this.arrow,
    filled: filled ?? this.filled,
    addText: addText ?? this.addText,
    emoji: emoji ?? this.emoji,
    keyboard: keyboard ?? this.keyboard,
    textHint: textHint ?? this.textHint,
    style: style ?? this.style,
    styleFilled: styleFilled ?? this.styleFilled,
    styleSemi: styleSemi ?? this.styleSemi,
    styleFramed: styleFramed ?? this.styleFramed,
    stylePlain: stylePlain ?? this.stylePlain,
    typeface: typeface ?? this.typeface,
    typefaces: typefaces ?? this.typefaces,
    align: align ?? this.align,
    alignStart: alignStart ?? this.alignStart,
    alignCenter: alignCenter ?? this.alignCenter,
    alignEnd: alignEnd ?? this.alignEnd,
    sticker: sticker ?? this.sticker,
    photo: photo ?? this.photo,
    menu: menu ?? this.menu,
    back: back ?? this.back,
    delete: delete ?? this.delete,
    edit: edit ?? this.edit,
    flip: flip ?? this.flip,
    bringForward: bringForward ?? this.bringForward,
    duplicate: duplicate ?? this.duplicate,
  );
}

/// The signs of drawing, texts and stickers; a host replaces the ones it has
/// its own for.
@immutable
final class EditorDrawGlyphs {
  /// Creates the signs; the defaults are the preset look.
  const EditorDrawGlyphs({
    this.pen = const EditorGlyph.icon(Icons.edit_outlined),
    this.marker = const EditorGlyph.icon(Icons.border_color_outlined),
    this.neon = const EditorGlyph.icon(Icons.fluorescent_outlined),
    this.arrowBrush = const EditorGlyph.path(_Paths.arrow, strokeWidth: 1.8),
    this.eraser = const EditorGlyph.path(_Paths.eraser, strokeWidth: 1.8),
    this.blur = const EditorGlyph.icon(Icons.blur_on_rounded),
    this.add = const EditorGlyph.icon(Icons.add_rounded),
    this.rectangle = const EditorGlyph.icon(Icons.crop_square_rounded),
    this.rectangleFilled = const EditorGlyph.icon(Icons.square_rounded),
    this.ellipse = const EditorGlyph.icon(Icons.circle_outlined),
    this.ellipseFilled = const EditorGlyph.icon(Icons.circle),
    this.star = const EditorGlyph.icon(Icons.star_outline_rounded),
    this.starFilled = const EditorGlyph.icon(Icons.star_rounded),
    this.bubble = const EditorGlyph.icon(Icons.chat_bubble_outline_rounded),
    this.bubbleFilled = const EditorGlyph.icon(Icons.chat_bubble_rounded),
    this.arrow = const EditorGlyph.icon(Icons.arrow_outward_rounded),
    this.filled = const EditorGlyph.icon(Icons.format_color_fill_rounded),
    this.fills = Duration.zero,
    this.delete = const EditorGlyph.icon(Icons.delete_outline_rounded),
    this.duplicate = const EditorGlyph.icon(Icons.copy_rounded),
    this.edit = const EditorGlyph.icon(Icons.edit_outlined),
    this.flip = const EditorGlyph.icon(Icons.flip_rounded),
    this.bringForward = const EditorGlyph.icon(Icons.flip_to_front_rounded),
    this.typeface = const EditorGlyph.icon(Icons.text_fields_rounded),
    this.alignLeft = const EditorGlyph.icon(Icons.format_align_left_rounded),
    this.alignCenter = const EditorGlyph.icon(
      Icons.format_align_center_rounded,
    ),
    this.alignRight = const EditorGlyph.icon(Icons.format_align_right_rounded),
    this.styleFilled = const EditorGlyph.path(_Paths.letterOutOfPlate),
    this.styleSemi = const EditorGlyph.path(_Paths.letterInCorners),
    this.styleFramed = const EditorGlyph.path(_Paths.letterInFrame),
    this.stylePlain = const EditorGlyph.path(_Paths.letter),
    this.typefaces = const EditorGlyph.icon(Icons.unfold_more_rounded),
    this.emoji = const EditorGlyph.icon(Icons.emoji_emotions_outlined),
    this.keyboard = const EditorGlyph.icon(Icons.keyboard_outlined),
  });

  /// The signs in a window: the brushes move under a pointer, a shape fills
  /// from its middle, and the lines of a text slide to their side.
  static const EditorDrawGlyphs $Desktop = EditorDrawGlyphs(
    pen: EditorGlyph.playing(EditorGlyph.icon(Icons.edit_outlined), turn: 0.04),
    marker: EditorGlyph.playing(
      EditorGlyph.icon(Icons.border_color_outlined),
      turn: 0.04,
    ),
    neon: EditorGlyph.playing(
      EditorGlyph.icon(Icons.fluorescent_outlined),
      grow: 0.12,
    ),
    arrowBrush: EditorGlyph.playing(
      EditorGlyph.path(_Paths.arrow, strokeWidth: 1.8),
      shift: Offset(2, -1),
    ),
    eraser: EditorGlyph.playing(
      EditorGlyph.path(_Paths.eraser, strokeWidth: 1.8),
      shift: Offset(-2.5, 0),
    ),
    blur: EditorGlyph.playing(
      EditorGlyph.icon(Icons.blur_on_rounded),
      grow: 0.18,
    ),
    fills: Duration(milliseconds: 160),
    alignLeft: EditorGlyph.between(_Paths.lines, at: -1, strokeWidth: 2),
    alignCenter: EditorGlyph.between(_Paths.lines, at: 0, strokeWidth: 2),
    alignRight: EditorGlyph.between(_Paths.lines, at: 1, strokeWidth: 2),
  );

  /// [PaintBrush.pen].
  final EditorGlyph pen;

  /// [PaintBrush.marker].
  final EditorGlyph marker;

  /// [PaintBrush.neon].
  final EditorGlyph neon;

  /// [PaintBrush.arrow].
  final EditorGlyph arrowBrush;

  /// [PaintBrush.eraser].
  final EditorGlyph eraser;

  /// [PaintBrush.blur].
  final EditorGlyph blur;

  /// Adds a shape or a text.
  final EditorGlyph add;

  /// [PaintShapeKind.rectangle], and the ones after it.
  final EditorGlyph rectangle;

  /// A filled one.
  final EditorGlyph rectangleFilled;

  /// [PaintShapeKind.ellipse].
  final EditorGlyph ellipse;

  /// A filled one.
  final EditorGlyph ellipseFilled;

  /// [PaintShapeKind.star].
  final EditorGlyph star;

  /// A filled one.
  final EditorGlyph starFilled;

  /// [PaintShapeKind.bubble].
  final EditorGlyph bubble;

  /// A filled one.
  final EditorGlyph bubbleFilled;

  /// [PaintShapeKind.arrow], which has nothing to fill.
  final EditorGlyph arrow;

  /// Whether shapes are filled.
  final EditorGlyph filled;

  /// How long the sign of a shape takes to get filled or empty where it stays
  /// in sight, as [EditorGlyph.filling]; zero to change at once.
  final Duration fills;

  /// Takes a shape away.
  final EditorGlyph delete;

  /// Makes another one like it.
  final EditorGlyph duplicate;

  /// Opens a text to type in it.
  final EditorGlyph edit;

  /// Mirrors what is selected.
  final EditorGlyph flip;

  /// Brings it over the others.
  final EditorGlyph bringForward;

  /// The typefaces, in a menu.
  final EditorGlyph typeface;

  /// Lines that begin at the left.
  final EditorGlyph alignLeft;

  /// Lines about their middle.
  final EditorGlyph alignCenter;

  /// Lines that end at the right.
  final EditorGlyph alignRight;

  /// [EntityTextStyle.filled].
  final EditorGlyph styleFilled;

  /// [EntityTextStyle.semi].
  final EditorGlyph styleSemi;

  /// [EntityTextStyle.framed].
  final EditorGlyph styleFramed;

  /// [EntityTextStyle.plain].
  final EditorGlyph stylePlain;

  /// Beside the name of the typeface: there are more.
  final EditorGlyph typefaces;

  /// The host's emoji for a text.
  final EditorGlyph emoji;

  /// Back to the keyboard.
  final EditorGlyph keyboard;

  /// The sign of [brush].
  EditorGlyph ofBrush(PaintBrush brush) => switch (brush) {
    PaintBrush.pen => pen,
    PaintBrush.marker => marker,
    PaintBrush.neon => neon,
    PaintBrush.arrow => arrowBrush,
    PaintBrush.eraser => eraser,
    PaintBrush.blur => blur,
  };

  /// The sign of a shape of [kind].
  EditorGlyph ofShape(PaintShapeKind kind, {bool isFilled = false}) =>
      switch (kind) {
        PaintShapeKind.rectangle => _filling(
          rectangle,
          rectangleFilled,
          isFilled: isFilled,
        ),
        PaintShapeKind.ellipse => _filling(
          ellipse,
          ellipseFilled,
          isFilled: isFilled,
        ),
        PaintShapeKind.star => _filling(star, starFilled, isFilled: isFilled),
        PaintShapeKind.bubble => _filling(
          bubble,
          bubbleFilled,
          isFilled: isFilled,
        ),
        PaintShapeKind.arrow => arrow,
      };

  EditorGlyph _filling(
    EditorGlyph outline,
    EditorGlyph filled, {
    required bool isFilled,
  }) => fills == Duration.zero
      ? (isFilled ? filled : outline)
      : EditorGlyph.filling(outline, filled, isFilled: isFilled, length: fills);

  /// The sign of [command] in the menu.
  EditorGlyph ofCommand(EntityCommand command) => switch (command) {
    EntityCommand.delete => delete,
    EntityCommand.edit => edit,
    EntityCommand.flip => flip,
    EntityCommand.bringForward => bringForward,
    EntityCommand.duplicate => duplicate,
    EntityCommand.style => styleFilled,
    EntityCommand.typeface => typeface,
    EntityCommand.align => alignCenter,
  };

  /// The sign of [style].
  EditorGlyph ofStyle(EntityTextStyle style) => switch (style) {
    EntityTextStyle.filled => styleFilled,
    EntityTextStyle.semi => styleSemi,
    EntityTextStyle.framed => styleFramed,
    EntityTextStyle.plain => stylePlain,
  };

  /// The sign of [align] in a text that is read in [direction].
  EditorGlyph ofAlign(EntityTextAlign align, TextDirection direction) =>
      switch ((align, direction)) {
        (EntityTextAlign.center, _) => alignCenter,
        (EntityTextAlign.start, TextDirection.ltr) ||
        (EntityTextAlign.end, TextDirection.rtl) => alignLeft,
        (EntityTextAlign.end, TextDirection.ltr) ||
        (EntityTextAlign.start, TextDirection.rtl) => alignRight,
      };

  /// These signs with the given fields replaced.
  EditorDrawGlyphs copyWith({
    EditorGlyph? pen,
    EditorGlyph? marker,
    EditorGlyph? neon,
    EditorGlyph? arrowBrush,
    EditorGlyph? eraser,
    EditorGlyph? blur,
    EditorGlyph? add,
    EditorGlyph? rectangle,
    EditorGlyph? rectangleFilled,
    EditorGlyph? ellipse,
    EditorGlyph? ellipseFilled,
    EditorGlyph? star,
    EditorGlyph? starFilled,
    EditorGlyph? bubble,
    EditorGlyph? bubbleFilled,
    EditorGlyph? arrow,
    EditorGlyph? filled,
    Duration? fills,
    EditorGlyph? delete,
    EditorGlyph? duplicate,
    EditorGlyph? edit,
    EditorGlyph? flip,
    EditorGlyph? bringForward,
    EditorGlyph? typeface,
    EditorGlyph? alignLeft,
    EditorGlyph? alignCenter,
    EditorGlyph? alignRight,
    EditorGlyph? styleFilled,
    EditorGlyph? styleSemi,
    EditorGlyph? styleFramed,
    EditorGlyph? stylePlain,
    EditorGlyph? typefaces,
    EditorGlyph? emoji,
    EditorGlyph? keyboard,
  }) => EditorDrawGlyphs(
    pen: pen ?? this.pen,
    marker: marker ?? this.marker,
    neon: neon ?? this.neon,
    arrowBrush: arrowBrush ?? this.arrowBrush,
    eraser: eraser ?? this.eraser,
    blur: blur ?? this.blur,
    add: add ?? this.add,
    rectangle: rectangle ?? this.rectangle,
    rectangleFilled: rectangleFilled ?? this.rectangleFilled,
    ellipse: ellipse ?? this.ellipse,
    ellipseFilled: ellipseFilled ?? this.ellipseFilled,
    star: star ?? this.star,
    starFilled: starFilled ?? this.starFilled,
    bubble: bubble ?? this.bubble,
    bubbleFilled: bubbleFilled ?? this.bubbleFilled,
    arrow: arrow ?? this.arrow,
    filled: filled ?? this.filled,
    fills: fills ?? this.fills,
    delete: delete ?? this.delete,
    duplicate: duplicate ?? this.duplicate,
    edit: edit ?? this.edit,
    flip: flip ?? this.flip,
    bringForward: bringForward ?? this.bringForward,
    typeface: typeface ?? this.typeface,
    alignLeft: alignLeft ?? this.alignLeft,
    alignCenter: alignCenter ?? this.alignCenter,
    alignRight: alignRight ?? this.alignRight,
    styleFilled: styleFilled ?? this.styleFilled,
    styleSemi: styleSemi ?? this.styleSemi,
    styleFramed: styleFramed ?? this.styleFramed,
    stylePlain: stylePlain ?? this.stylePlain,
    typefaces: typefaces ?? this.typefaces,
    emoji: emoji ?? this.emoji,
    keyboard: keyboard ?? this.keyboard,
  );
}

abstract final class _Paths {
  // The lines of a text, the short ones at the left for -1 and at the right
  // for 1.
  static Path lines(double at) {
    final path = Path();
    for (var i = 0; i < 5; i++) {
      final isShort = i.isOdd;
      path
        ..moveTo(isShort ? 7 + 3 * at : 4, 4 + 4.0 * i)
        ..relativeLineTo(isShort ? 10 : 16, 0);
    }
    return path;
  }

  // A bent line with a head.
  static Path arrow() => Path()
    ..moveTo(4, 19.5)
    ..cubicTo(6, 11, 11, 7.5, 19.5, 7.5)
    ..moveTo(15.4, 3.4)
    ..lineTo(19.5, 7.5)
    ..lineTo(15.4, 11.6);

  // A block on its edge over the line it rubs out, and where its sleeve ends.
  static Path eraser() => Path()
    ..moveTo(8.8, 19.6)
    ..lineTo(4.4, 15.2)
    ..quadraticBezierTo(3.2, 14, 4.4, 12.8)
    ..lineTo(12.6, 4.6)
    ..quadraticBezierTo(13.8, 3.4, 15, 4.6)
    ..lineTo(19.8, 9.4)
    ..quadraticBezierTo(21, 10.6, 19.8, 11.8)
    ..lineTo(12, 19.6)
    ..close()
    ..moveTo(8.5, 8.7)
    ..lineTo(15.7, 15.9)
    ..moveTo(12, 19.6)
    ..lineTo(20.4, 19.6);

  static void _letter(Path path, {required double scale}) {
    Offset at(double x, double y) =>
        const Offset(12, 12) + Offset(x - 12, y - 12) * scale;
    path
      ..addPolygon([
        at(10.6, 4),
        at(13.4, 4),
        at(19.4, 20),
        at(16.9, 20),
        at(15.4, 15.8),
        at(8.6, 15.8),
        at(7.1, 20),
        at(4.6, 20),
      ], true)
      ..addPolygon([at(12, 6.6), at(14.6, 13.7), at(9.4, 13.7)], true);
  }

  static RRect _plate(double inset) => RRect.fromRectAndRadius(
    const Rect.fromLTWH(2, 2, 20, 20).deflate(inset),
    Radius.circular(5 - inset),
  );

  static Path letter() {
    final path = Path()..fillType = PathFillType.evenOdd;
    _letter(path, scale: 1);
    return path;
  }

  static Path letterOutOfPlate() {
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(_plate(0));
    _letter(path, scale: 0.7);
    return path;
  }

  static Path letterInFrame() {
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(_plate(0))
      ..addRRect(_plate(1.7));
    _letter(path, scale: 0.62);
    return path;
  }

  // Of the frame only the corners: it is there, and seen through.
  static Path letterInCorners() {
    final sides = Path()
      ..addRect(const Rect.fromLTRB(9, 0, 15, 24))
      ..addRect(const Rect.fromLTRB(0, 9, 24, 15));
    final frame = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(_plate(0))
      ..addRRect(_plate(1.7));
    return Path.combine(
      PathOperation.union,
      Path.combine(PathOperation.difference, frame, sides),
      _small(),
    );
  }

  static Path _small() {
    final path = Path()..fillType = PathFillType.evenOdd;
    _letter(path, scale: 0.62);
    return path;
  }
}
