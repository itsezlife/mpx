import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/paint/paint.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/shell/shell.dart';

/// The rows of controls the drawing has, one at a time.
enum EditorDrawSection {
  /// The brushes and the shapes.
  paint,

  /// What the host has: stickers, photos.
  stickers,

  /// How a text looks.
  text,
}

/// What the drawing controls show and do, without a widget: which row is
/// there, whose colour and size they set.
///
/// It keeps nothing of its own; all is read from [surface] and commanded on
/// it.
@immutable
final class EditorDrawActions {
  /// The actions on [surface].
  const EditorDrawActions(this.surface);

  /// The surface.
  final EditSurfaceController surface;

  PaintController get _paint => surface.session.paint;
  EntitiesController get _entities => surface.session.entities;
  Set<EditTool> get _tools => surface.session.brief.tools;

  /// What changes any of this.
  Listenable get changes => Listenable.merge([
    surface,
    _paint,
    _entities,
    surface.isColoursOpen,
    ?surface.slots.textPanel?.isOpen,
  ]);

  // --- Rows -------------------------------------------------------------------

  /// The rows there are, in the order of their tabs.
  List<EditorDrawSection> get sections => [
    if (hasBrushes || hasShapes) EditorDrawSection.paint,
    if (_tools.contains(EditTool.stickers) && surface.slots.pickEntity != null)
      EditorDrawSection.stickers,
    if (_tools.contains(EditTool.text)) EditorDrawSection.text,
  ];

  /// Whether there are brushes.
  bool get hasBrushes => _tools.contains(EditTool.brush);

  /// Whether there are shapes.
  bool get hasShapes => _tools.contains(EditTool.shapes);

  /// The row that is there. A selected text has its own, whatever tool it was
  /// selected in.
  EditorDrawSection get section => switch (surface.value.tool) {
    EditTool.text || EditTool.stickers => switch (_entities.selected) {
      EditEntity$Text() => EditorDrawSection.text,
      null when surface.value.tool == EditTool.text => EditorDrawSection.text,
      _ => EditorDrawSection.stickers,
    },
    _ => EditorDrawSection.paint,
  };

  /// Goes to [section] by its tab: a text to type into, the host's stickers.
  ///
  /// [context] is the button's.
  void open(EditorDrawSection section, BuildContext context) {
    switch (section) {
      case EditorDrawSection.paint:
        if (this.section == section) return;
        surface.enter(hasBrushes ? EditTool.brush : EditTool.shapes);
      case EditorDrawSection.stickers:
        pick(EditContentKind.sticker, context);
      case EditorDrawSection.text:
        if (this.section != section || _entities.selected == null) addText();
    }
  }

  /// Asks the host for [kind]. [context] is the button's: a panel of the
  /// host's opens beside it.
  void pick(EditContentKind kind, BuildContext context) {
    if (!surface.enter(EditTool.stickers)) return;
    surface.pickEntity(context, kind, anchor: _placeOf(context)).ignore();
  }

  // On the screen.
  static Rect _placeOf(BuildContext context) => switch (context
      .findRenderObject()) {
    final RenderBox button => button.localToGlobal(Offset.zero) & button.size,
    _ => Rect.zero,
  };

  /// Adds a text and types into it. While the last one is empty it is that
  /// one: a burst of taps is one text.
  void addText() {
    if (surface.enter(EditTool.text)) _entities.addText();
  }

  // --- Brushes and shapes -----------------------------------------------------

  /// The brush whose mark is on: none while a shape is.
  PaintBrush? get brush => shape == null ? _paint.value.brush : null;

  /// The kind of the selected shape, or of the one the next touch draws.
  PaintShapeKind? get shape =>
      _paint.value.armed ??
      switch (_paint.value.shape) {
        PaintShape$Figure(:final kind) => switch (kind) {
          FigureKind.rectangle => PaintShapeKind.rectangle,
          FigureKind.ellipse => PaintShapeKind.ellipse,
          FigureKind.star => PaintShapeKind.star,
        },
        PaintShape$Bubble() => PaintShapeKind.bubble,
        PaintShape$Arrow() => PaintShapeKind.arrow,
        null => null,
      };

  /// Takes [brush].
  void takeBrush(PaintBrush brush) {
    surface.closeColours();
    if (this.brush == brush && surface.value.tool == EditTool.brush) return;
    if (surface.enter(EditTool.brush)) _paint.setBrush(brush);
  }

  /// Adds a shape of [kind], or takes it to draw one.
  void takeShape(PaintShapeKind kind) {
    if (surface.enter(EditTool.shapes)) _paint.chooseShape(kind);
  }

  /// Takes back the choice of a shape to draw. Returns whether there was one.
  bool putShapeAway() => _paint.disarmShape();

  // The tool a shape is made with, under a brush that has no colour.
  PaintBrush get _ink {
    final PaintState(:brush, :shape) = _paint.value;
    return shape != null && !brush.usesColor ? PaintBrush.pen : brush;
  }

  // --- Colour and size --------------------------------------------------------

  /// The colour of what is selected, else of what comes next; null where
  /// there is none: the eraser, the blur, a sticker.
  EditColor? get colour => switch (section) {
    EditorDrawSection.paint =>
      _paint.value.shape?.color ??
          (_ink.usesColor ? _paint.value.tools[_ink]!.color : null),
    EditorDrawSection.stickers => null,
    EditorDrawSection.text => switch (_entities.selected) {
      EditEntity$Text(:final color) => color,
      _ => _entities.look.color,
    },
  };

  /// Whether the colours are on the bar in place of the row; not while there is
  /// nothing they are for.
  bool get isChoosingColour => surface.isColoursOpen.value && colour != null;

  /// Takes [colour] from the bar, which has its row again.
  void takeColour(EditColor colour) {
    setColour(colour);
    surface.closeColours();
  }

  /// Sets [colour]; more of the same change comes until it [isDone].
  void setColour(EditColor colour, {bool isDone = true}) {
    switch (section) {
      case EditorDrawSection.paint:
        _paint.setColor(colour, isDone: isDone);
      case EditorDrawSection.stickers:
        break;
      case EditorDrawSection.text:
        _entities.restyle(color: colour, isDone: isDone);
    }
  }

  /// The size of the brush or the text, from 0 to 1; null where there is
  /// none.
  double? get size {
    switch (section) {
      case EditorDrawSection.paint:
        return _paint.value.tools[_ink]!.size;
      case EditorDrawSection.stickers:
        return null;
      case EditorDrawSection.text:
        final (:least, :most, first: _) = _textSizes;
        final size = switch (_entities.selected) {
          EditEntity$Text(:final size) => size,
          _ => _entities.look.size,
        };
        return ((size - least) / (most - least)).clamp(0, 1);
    }
  }

  ({double least, double most, double first}) get _textSizes =>
      _entities.policy.textSizesOn(_entities.source);

  /// Sets the [size]; more of the same change comes until it [isDone].
  void setSize(double size, {bool isDone = true}) {
    final share = size.clamp(0.0, 1.0);
    switch (section) {
      case EditorDrawSection.paint:
        _paint.setSize(share, isDone: isDone);
      case EditorDrawSection.stickers:
        break;
      case EditorDrawSection.text:
        final (:least, :most, first: _) = _textSizes;
        _entities.restyle(size: least + (most - least) * share, isDone: isDone);
    }
  }

  /// How wide the brush draws on the screen, to show it while its size is
  /// set; null for a shape and a text, which show it themselves.
  double? get brushWidth {
    final view = surface.canvas?.view.value;
    final state = _paint.value;
    if (view == null ||
        section != EditorDrawSection.paint ||
        state.shape != null) {
      return null;
    }
    return _paint.policy
        .sizesOf(state.brush)
        .at(state.tool.size, view.result.size / view.zoom);
  }

  // --- Texts ------------------------------------------------------------------

  /// How the selected text looks, else the next one.
  EntityTextLook get text => switch (_entities.selected) {
    EditEntity$Text(
      :final style,
      :final color,
      :final typeface,
      :final align,
      :final size,
    ) =>
      EntityTextLook(
        style: style,
        color: color,
        typeface: typeface,
        align: align,
        size: size,
      ),
    _ => _entities.look,
  };

  /// Lines up the text the next way: start, middle, end.
  void nextAlign() {
    const all = EntityTextAlign.values;
    _entities.restyle(align: all[(all.indexOf(text.align) + 1) % all.length]);
  }

  /// Puts the next style behind the letters.
  void nextStyle() => _entities.nextStyle();

  /// Whether the host has emoji for a text.
  bool get hasEmoji => surface.slots.textPanel != null;

  /// Whether the host's emoji are there, in place of the keyboard.
  bool get isEmojiOpen => surface.slots.textPanel?.isOpen.value ?? false;

  /// Opens the host's emoji for the text that is typed, or goes back to the
  /// keyboard. With none typed it is the selected one, else a new one.
  ///
  /// [context] is the button's.
  void toggleEmoji(BuildContext context) {
    if (_entities.value.phase is! EntitiesPhase$Editing) {
      if (!surface.enter(EditTool.text)) return;
      switch (_entities.selected) {
        case EditEntity$Text(:final id):
          _entities.startEdit(id);
        case _:
          _entities.addText();
      }
    }
    surface.toggleTextPanel(anchor: _placeOf(context));
  }
}
