import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/draw/draw_actions.dart';
import 'package:mpx_editor/src/skin/draw/draw_look.dart';
import 'package:mpx_editor/src/skin/draw/draw_size.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/editor_switch.dart';
import 'package:mpx_editor/src/skin/menu/editor_menu.dart';
import 'package:mpx_editor/src/skin/menu/editor_menu_entry.dart';
import 'package:mpx_editor/src/skin/menu/editor_menu_policy.dart';
import 'package:mpx_editor/src/skin/menu/editor_popover.dart';
import 'package:mpx_editor/src/skin/window/window_size.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// What the drawing has over the picture: the marks of what is selected, the
/// text that is typed, the size, undo at the top, and the menu.
class EditorDrawOverlay extends StatelessWidget {
  /// The overlay of [surface].
  const EditorDrawOverlay({
    required this.surface,
    required this.look,
    this.hasSize = true,
    this.hasTop = true,
    super.key,
  });

  /// The height of what is at the top.
  static const double topExtent = 48;

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  /// Whether the size lies over the picture; when not it is beside it.
  final bool hasSize;

  /// Whether undo lies over the picture, at its top; when not it is on a bar.
  final bool hasTop;

  @override
  Widget build(BuildContext context) {
    final EditSurfaceController(:session) = surface;
    final entities = session.entities;
    final draw = look.draw;
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: CustomPaint(
            painter: PaintMarksPainter(session.paint, tokens: draw.marks),
          ),
        ),
        EntityMarks(controller: entities, tokens: draw.marks),
        EntityTextField(
          controller: entities,
          pictures: session.preview?.pictures,
          framesHint: look.formOf(surface) == EditorForm.window,
          onEscape: surface.closeTextPanel,
        ),
        if (hasSize)
          switch (look.formOf(surface)) {
            EditorForm.window => EditorWindowDrawSize(
              actions: EditorDrawActions(surface),
              label: draw.labels.size,
              tokens: look.tokens.window.size,
            ),
            _ => EditorDrawSize(
              actions: EditorDrawActions(surface),
              look: draw,
            ),
          },
        if (hasTop && surface.offersUndo) _Top(surface: surface, look: look),
        EditorEntityMenu(surface: surface, look: draw),
      ],
    );
  }
}

/// Undo, redo, and a way to begin anew; Clear and Done in their place while
/// the keyboard is there for a text.
class _Top extends StatelessWidget {
  const _Top({required this.surface, required this.look});

  static const Duration _calm = Duration(milliseconds: 400);

  final EditSurfaceController surface;
  final EditorLook look;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:draw, :labels, :glyphs, tokens: bars) = look;
    final EditorDrawLook(:tokens) = draw;
    final EditSurfaceController(:session) = surface;
    final safe = MediaQuery.viewPaddingOf(context);
    final actions = EditorDrawActions(surface);
    return ListenableBuilder(
      listenable: Listenable.merge([actions.changes, session]),
      builder: (context, _) {
        final (canUndo, canRedo) = switch (session.value) {
          EditSessionState$Editing(:final canUndo, :final canRedo) => (
            canUndo,
            canRedo,
          ),
          _ => (false, false),
        };
        final canClear =
            actions.section == EditorDrawSection.paint &&
            session.paint.value.paint != null;
        final isTyping =
            session.entities.value.phase is EntitiesPhase$Editing &&
            EditKeyboard.isUpOf(context);
        return Align(
          alignment: Alignment.topCenter,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [tokens.topShade, tokens.topShade.withValues(alpha: 0)],
              ),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                safe.left + 8,
                safe.top,
                safe.right + 8,
                0,
              ),
              child: SizedBox(
                height: EditorDrawOverlay.topExtent,
                child: EditorSwitch(
                  id: isTyping,
                  motion: look.motion.drawTop,
                  // Undo lies under Clear, and clearing all under Done.
                  calm: _calm,
                  child: isTyping
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            for (final (label, event) in [
                              (
                                // The word says what the button does.
                                switch (surface.policy.typing.of(
                                  EditTypingEvent.clear,
                                )) {
                                  EditTypingAnswer.drops => labels.cancel,
                                  _ => draw.labels.clearText,
                                },
                                EditTypingEvent.clear,
                              ),
                              (labels.done, EditTypingEvent.done),
                            ])
                              Flexible(
                                child: EditorButton(
                                  label: label,
                                  tokens: bars,
                                  onPressed: () => surface.endTyping(event),
                                ),
                              ),
                          ],
                        )
                      : Row(
                          children: [
                            _TopGlyph(
                              glyph: glyphs.undo,
                              label: labels.undo,
                              tokens: tokens,
                              onPressed: canUndo ? surface.undo : null,
                            ),
                            _TopGlyph(
                              glyph: glyphs.redo,
                              label: labels.redo,
                              tokens: tokens,
                              onPressed: canRedo ? surface.redo : null,
                            ),
                            Expanded(
                              child: Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: _Shown(
                                  tokens: tokens,
                                  isShown: canClear,
                                  child: EditorButton(
                                    label: draw.labels.clear,
                                    tokens: bars,
                                    onPressed: session.paint.clear,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TopGlyph extends StatelessWidget {
  const _TopGlyph({
    required this.glyph,
    required this.label,
    required this.tokens,
    required this.onPressed,
  });

  final EditorGlyph glyph;
  final String label;
  final EditorDrawTokens tokens;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    duration: tokens.fades,
    opacity: onPressed == null ? tokens.dimmed : 1,
    child: EditorPress(
      label: label,
      shape: const EditorPressShape.circle(20),
      onPressed: onPressed,
      child: SizedBox.square(
        dimension: 44,
        child: Center(
          child: EditorGlyphView(
            glyph,
            color: tokens.foreground,
            size: tokens.glyph,
            // All of it is.
            dims: false,
          ),
        ),
      ),
    ),
  );
}

/// Fades what is not there now, and takes it from fingers and readers.
class _Shown extends StatelessWidget {
  const _Shown({
    required this.tokens,
    required this.isShown,
    required this.child,
  });

  final EditorDrawTokens tokens;
  final bool isShown;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !isShown,
    child: ExcludeSemantics(
      excluding: !isShown,
      child: ExcludeFocus(
        excluding: !isShown,
        child: AnimatedOpacity(
          duration: tokens.fades,
          opacity: isShown ? 1 : 0,
          child: child,
        ),
      ),
    ),
  );
}

/// The menu of the selected entity, open as long as the engine says so. A
/// touch on the picture closes it, and does nothing else.
class EditorEntityMenu extends StatefulWidget {
  /// The menu over the picture of [surface].
  const EditorEntityMenu({
    required this.surface,
    required this.look,
    super.key,
  });

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorDrawLook look;

  @override
  State<EditorEntityMenu> createState() => _EditorEntityMenuState();
}

class _EditorEntityMenuState extends State<EditorEntityMenu> {
  // How far over the middle of the entity the row ends.
  static const double _overMiddle = 32;

  // The last one there was, with its place: it is seen going.
  EntityMenu? _menu;
  Rect _anchor = Rect.zero;
  List<EditorMenuEntry> _entries = const [];
  bool _isOpen = false;
  int _count = 0;

  EntitiesController get _entities => widget.surface.session.entities;
  EditorDrawActions get _actions => EditorDrawActions(widget.surface);
  EditorMenuPolicy get _policy =>
      widget.look.menu ??
      EditorMenuPolicy.forEnvironment(widget.surface.policy.environment);

  void _follow() {
    final menu = switch (_entities.value.phase) {
      EntitiesPhase$Menu(:final menu) => menu,
      _ => null,
    };
    final box = _entities.scene.value?.selection;
    if (menu == null || box == null) {
      _isOpen = false;
      return;
    }
    if (!_isOpen || menu != _menu) _count++;
    _isOpen = true;
    _menu = menu;
    _anchor = switch (_policy.place) {
      EditorMenuPlace.middle => Rect.fromCenter(
        center: box.center - Offset(0, _overMiddle - widget.look.popover.gap),
        width: 0,
        height: 0,
      ),
      EditorMenuPlace.pointer when menu.at != null => menu.at! & Size.zero,
      _ => box.bounds.inflate(box.inset),
    };
    _entries = [
      for (final (index, command) in menu.commands.indexed) ...[
        if (_policy.showsAll &&
            index > 0 &&
            _isLook(command) != _isLook(menu.commands[index - 1]))
          const EditorMenuEntry.separator(),
        ..._entriesOf(command),
      ],
    ];
  }

  static List<EditorMenuEntry> _asTheyAre(List<EditorMenuEntry> entries) =>
      entries;

  static bool _isLook(EntityCommand command) => switch (command) {
    EntityCommand.style ||
    EntityCommand.typeface ||
    EntityCommand.align => true,
    _ => false,
  };

  List<EditorMenuEntry> _entriesOf(EntityCommand command) {
    final labels = widget.look.labels;
    final glyphs = widget.look.glyphs;
    final text = _actions.text;
    // The engine closes its menu with the command; the look of the text is
    // set after it.
    EditorMenuEntry choice(
      String label, {
      required bool isChecked,
      required VoidCallback set,
      EditorGlyph? glyph,
    }) => EditorMenuEntry.item(
      label: label,
      glyph: glyph,
      isChecked: isChecked,
      onChosen: () {
        _entities.run(command);
        set();
      },
    );
    final label = labels.nameOfCommand(command);
    final showsAll = _policy.showsAll;
    final sign = showsAll ? glyphs.ofCommand(command) : null;
    final direction = Directionality.of(context);
    List<EditorMenuEntry> group(List<EditorMenuEntry> entries) => [
      EditorMenuEntry.group(label: label, glyph: sign, entries: entries),
    ];
    return switch (command) {
      EntityCommand.style => (showsAll ? _asTheyAre : group)([
        for (final style in _entities.policy.textStyles)
          choice(
            labels.nameOfStyle(style),
            glyph: glyphs.ofStyle(style),
            isChecked: text.style == style,
            set: () => _entities.restyle(style: style),
          ),
      ]),
      EntityCommand.typeface => group([
        for (final (index, key) in _entities.policy.typefaces.all.keys.indexed)
          choice(
            labels.nameOfTypeface(key, index: index),
            isChecked: text.typeface == key,
            set: () => _entities.restyle(typeface: key),
          ),
      ]),
      EntityCommand.align when showsAll => [
        EditorMenuEntry.item(
          label: label,
          semantics: '$label, ${labels.nameOfAlign(text.align)}',
          glyph: glyphs.ofAlign(text.align, direction),
          keepsOpen: true,
          onChosen: _entities.nextAlign,
        ),
      ],
      EntityCommand.align => group([
        for (final align in EntityTextAlign.values)
          choice(
            labels.nameOfAlign(align),
            glyph: glyphs.ofAlign(align, direction),
            isChecked: text.align == align,
            set: () => _entities.restyle(align: align),
          ),
      ]),
      _ => [
        EditorMenuEntry.item(
          label: label,
          glyph: sign,
          shortcut: switch (command) {
            EntityCommand.delete => EditShortcut.delete,
            EntityCommand.duplicate => EditShortcut.duplicate,
            EntityCommand.flip => EditShortcut.flip,
            _ => null,
          }?.nameIn(widget.surface.policy.shortcuts),
          onChosen: () => _entities.run(command),
        ),
      ],
    };
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_entities, _entities.scene]),
    builder: (context, _) {
      _follow();
      final view = widget.surface.canvas?.view.value;
      if (_menu == null || view == null) return const SizedBox.shrink();
      final policy = _policy;
      final isAtPointer =
          policy.place == EditorMenuPlace.pointer && _menu!.at != null;
      final popover = widget.look.popover;
      return EditorMenu(
        key: ValueKey(_count),
        entries: _entries,
        anchor: _anchor,
        label: widget.look.labels.menu,
        back: widget.look.labels.back,
        form: policy.form,
        side: isAtPointer ? EditorPopoverSide.corner : EditorPopoverSide.above,
        rowExtent: policy.rowExtent,
        check: policy.check,
        opensBeside: policy.opensBeside,
        tokens: popover.copyWith(leastWidth: popover.leastEntityWidth),
        // Only where the bars leave room for the picture.
        padding: EdgeInsets.fromLTRB(
          view.area.left,
          view.area.top,
          view.size.width - view.area.right,
          view.size.height - view.area.bottom,
        ),
        isOpen: _isOpen,
        // The anchor follows the picture, and each choice is a command.
        closesOnResize: false,
        onClose: () {},
      );
    },
  );
}
