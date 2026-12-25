import 'dart:async';
import 'dart:math' as math;

import 'package:characters/characters.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/canvas/canvas.dart';
import 'package:mpx_editor/src/canvas/canvas_snap_track.dart';
import 'package:mpx_editor/src/color/color_memory.dart';
import 'package:mpx_editor/src/entities/entities_policy.dart';
import 'package:mpx_editor/src/entities/entities_scene.dart';
import 'package:mpx_editor/src/entities/entities_state.dart';
import 'package:mpx_editor/src/entities/entity_inline_text.dart';
import 'package:mpx_editor/src/entities/entity_pick.dart';
import 'package:mpx_editor/src/entities/entity_text_look.dart';
import 'package:mpx_editor/src/entities/entity_text_painter.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';
import 'package:mpx_editor/src/policy/editor_memory.dart';

/// Gives the size of a text at scale 1, in source pixels.
typedef EntityTextMeasure = SourceSize Function(EditEntity$Text text);

/// What lies over one picture (texts, host content, photos), without a
/// widget: what is selected, what fingers do to it, and the commands.
///
/// It takes and gives the recipe's [EntitiesPart] and knows nothing of the
/// rest of the recipe:
///
/// ```dart
/// final entities = EntitiesController(
///   source: const MediaDimensions(4000, 3000),
/// );
/// await entities.pick(openStickers);
/// final part = entities.value.part;
/// ```
///
/// That much works on its own. As a [CanvasTool] it gets fingers and time
/// from the canvas; the [scene] says where the selection's frame and the
/// guide lines are, in the canvas's coordinates. The entities themselves are
/// drawn with the picture.
///
/// The [value] follows every move, for the picture to follow. What happens
/// once (a finished step, a moment for a haptic) comes through
/// [addEventListener].
///
/// A new entity stands upright and unmirrored as the user sees the picture,
/// whatever the crop does to it, and is as large against what is in view.
final class EntitiesController
    with CanvasTool
    implements ValueListenable<EntitiesState> {
  /// Creates the entities of a picture of [source] size, upright, from
  /// [part] (null for none).
  ///
  /// [policy] is the preset of [environment] when null, and that is this
  /// platform's when null; a policy that was not given goes on following what
  /// the user points with. [look] is how a new text looks; when null, the
  /// preset look in the colour the last text had, by what [memory] holds.
  /// [measureText] is the size the render draws a text at when null.
  /// [textHint] is what an empty text shows.
  EntitiesController({
    required this.source,
    EntitiesPart? part,
    EntitiesPolicy? policy,
    EditEnvironment? environment,
    EntityTextLook? look,
    EditorMemory? memory,
    EntityTextMeasure? measureText,
    String? textHint,
  }) : _textHint = textHint,
       _colors = ColorMemory(memory),
       _measureText = measureText {
    final place = environment ?? EditEnvironment.forPlatform();
    _policy = policy ?? EntitiesPolicy.forEnvironment(place);
    _environment = policy == null ? place : null;
    _look = look ?? EntityTextLook(size: _policy.textSizesOn(source).first);
    _painters = EntityTextPainters(source, typefaces: _policy.typefaces);
    _entities = [...?part?.entities];
    _reported = _part;
    _state = ValueNotifier(_buildState());
    if (look == null) unawaited(_recallColor());
  }

  Future<void> _recallColor() async {
    final color = await _colors.colorOf(ColorMemory.text);
    // What the user chose meanwhile counts.
    if (color == null || _isDisposed || _hasChosenColor) return;
    _look = _look.copyWith(color: color);
  }

  /// Two clicks closer together than this are a double click.
  static const Duration _doubleTap = Duration(milliseconds: 300);

  /// How long a guide line takes to show and to go.
  static const Duration _guideFade = Duration(milliseconds: 150);

  /// The picture's size, upright.
  final MediaDimensions source;

  final EntityTextMeasure? _measureText;
  String? _textHint;
  late EntityTextPainters _painters;
  late EntitiesPolicy _policy;
  // What the policy is the preset of; null when it is the host's.
  EditEnvironment? _environment;
  late EntityTextLook _look;
  final ColorMemory _colors;
  bool _hasChosenColor = false;

  late final ValueNotifier<EntitiesState> _state;
  final ValueNotifier<EntitiesScene?> _scene = ValueNotifier(null);
  final ValueNotifier<bool> _needsFrames = ValueNotifier(false);
  final ValueNotifier<bool> _wantsKeyboard = ValueNotifier(true);
  final ObserverList<ValueChanged<EntitiesEvent>> _listeners = ObserverList();
  final List<EntitiesEvent> _pending = [];
  bool _isDisposed = false;

  // Back to front. A text being edited is here while it is still empty.
  late List<EditEntity> _entities;
  EntityId? _selected;
  EntitiesPart? _reported;
  EntityMenu? _menu;
  _Edit? _edit;
  bool _isPicking = false;
  int _lastId = 0;

  CanvasView? _view;

  // --- What it is -------------------------------------------------------------

  @override
  EntitiesState get value => _state.value;

  /// What to draw over the picture; null before the canvas shows it.
  ValueListenable<EntitiesScene?> get scene => _scene;

  @override
  ValueListenable<bool> get needsFrames => _needsFrames;

  /// How the entities answer. Another policy ends what is going on; one that
  /// was set stays, whatever the user points with.
  EntitiesPolicy get policy => _policy;
  set policy(EntitiesPolicy policy) {
    _environment = null;
    _follow(policy);
  }

  void _follow(EntitiesPolicy policy) {
    if (policy == _policy) return;
    _finish();
    if (policy.typefaces != _policy.typefaces) {
      _painters.dispose();
      _painters = EntityTextPainters(source, typefaces: policy.typefaces);
    }
    _policy = policy;
    _publish();
  }

  /// How the next text will look: the user's last choices.
  EntityTextLook get look => _look;

  /// The selected entity, a text still empty included; null when none is.
  EditEntity? get selected => _find(_selected);

  /// Whether another entity may be added.
  bool get canAdd =>
      _policy.maxEntities == null || _entities.length < _policy.maxEntities!;

  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _state.removeListener(listener);

  /// Calls [listener] for every [EntitiesEvent], after the [value] it comes
  /// with.
  void addEventListener(ValueChanged<EntitiesEvent> listener) =>
      _listeners.add(listener);

  /// Stops calling [listener].
  void removeEventListener(ValueChanged<EntitiesEvent> listener) =>
      _listeners.remove(listener);

  /// Releases the controller.
  void dispose() {
    _isDisposed = true;
    _state.dispose();
    _scene.dispose();
    _needsFrames.dispose();
    _wantsKeyboard.dispose();
    _painters.dispose();
  }

  /// What an empty text shows, in the app's language; null for nothing. It is
  /// never in the recipe.
  String? get textHint => _textHint;
  set textHint(String? hint) {
    if (hint == _textHint) return;
    _textHint = hint;
    _publish();
  }

  /// [text] as it is seen here: while it is empty, one that says [textHint].
  /// Whoever measures or shows a text under edit takes this one, so the frame
  /// is around what is there.
  EditEntity$Text shown(EditEntity$Text text) => switch (_textHint) {
    final hint? when text.text.isEmpty => text.copyWith(text: hint),
    _ => text,
  };

  // --- Commands: the selection ------------------------------------------------

  /// Selects the entity [id], or none. It ends the editing of another text.
  void select(EntityId? id) {
    if (id != null && _find(id) == null || !_takesCommand()) return;
    _select(id);
    _report();
    _publish();
  }

  /// Opens the menu of the selected entity, [at] a place on the canvas or by
  /// its frame.
  void openMenu({Offset? at}) {
    if (!_takesCommand()) return;
    _openMenu(at);
    _publish();
  }

  /// Closes the menu.
  void closeMenu() {
    if (_menu == null) return;
    _menu = null;
    _publish();
  }

  /// Does what the user chose in the open menu, and closes it. Returns false
  /// when there is more to choose (a style, a typeface, a side): the skin
  /// offers it and calls [restyle].
  ///
  /// Nothing without an open menu, so a burst of taps on an item is one.
  bool run(EntityCommand command) {
    if (!(_menu?.commands.contains(command) ?? false)) return true;
    switch (command) {
      case EntityCommand.delete:
        remove();
      case EntityCommand.edit:
        startEdit();
      case EntityCommand.flip:
        flip();
      case EntityCommand.bringForward:
        bringForward();
      case EntityCommand.duplicate:
        duplicate();
      case EntityCommand.style || EntityCommand.typeface || EntityCommand.align:
        closeMenu();
        return false;
    }
    return true;
  }

  /// One level back, for Escape: closes the menu, else drops what was typed,
  /// else deselects. Returns false when there was nothing to leave.
  bool back() {
    if (_menu != null) {
      closeMenu();
    } else if (_edit != null) {
      cancelEdit();
    } else if (_selected != null) {
      select(null);
    } else {
      return false;
    }
    return true;
  }

  // --- Commands: the entities -------------------------------------------------

  /// Asks the host for content with [ask] and adds what it gives. Returns the
  /// new entity, or null when there is none.
  ///
  /// While a request is open another one is dropped. An answer after
  /// [dispose] is ignored.
  Future<EntityId?> pick(EntityPicker ask) async {
    if (_isDisposed || _isPicking || !canAdd) return null;
    _isPicking = true;
    _publish();
    final EntityPick? pick;
    try {
      pick = await ask();
    } finally {
      _isPicking = false;
      if (!_isDisposed) _publish();
    }
    return pick == null || _isDisposed ? null : add(pick);
  }

  /// Adds [pick] in the middle of what is in view and selects it; null when
  /// there may be no more. It ends what is going on.
  EntityId? add(EntityPick pick) {
    if (_isDisposed) return null;
    _finish();
    _endEdit();
    if (!canAdd) return null;
    final shape = pick.size;
    final side = _policy.contentByHeight && shape.width <= shape.height
        // No wider than the picture.
        ? math.min(
            source.height * _policy.contentShare,
            source.width * shape.height / shape.width,
          )
        : source.width * _policy.contentShare;
    final factor = side / math.max(shape.width, shape.height);
    final size = SourceSize(shape.width * factor, shape.height * factor);
    final placement = _newPlacement(_policy.contentScale);
    final id = _newId();
    _add(switch (pick) {
      EntityPick$Host(:final content, :final hint, :final animated) =>
        EditEntity$Host(
          id: id,
          placement: placement,
          content: content,
          hint: hint,
          baseSize: size,
          animated: animated,
        ),
      EntityPick$Photo(:final asset) => EditEntity$Photo(
        id: id,
        placement: placement,
        asset: asset,
        baseSize: size,
      ),
    });
    _report();
    _publish();
    return id;
  }

  /// Adds an empty text in the middle of what is in view and starts to edit
  /// it. Nothing while the text being edited is a new one still empty.
  void addText() {
    if (_edit case final edit? when edit.before == null) {
      if (_isBlank(selected)) return;
    }
    if (!_takesCommand()) return;
    _endEdit();
    if (canAdd) {
      final id = _newId();
      _add(
        EditEntity$Text(
          id: id,
          placement: _newPlacement(1),
          text: '',
          style: _look.style,
          color: _look.color,
          typeface: _look.typeface,
          align: _look.align,
          size: _textSize(_look.size),
          maxWidth: source.width - _policy.textMargin,
        ),
      );
      _beginEdit(id, null);
    }
    _report();
    _publish();
  }

  /// Takes the selected entity away.
  void remove() {
    final id = _selected;
    if (id == null || !_takesCommand()) return;
    _edit = null;
    _remove(id);
    _report();
    _publish();
  }

  /// Adds a copy of the selected text or host content beside it, and selects
  /// the copy.
  void duplicate() {
    if (!_takesCommand()) return;
    _endEdit();
    final entity = selected;
    if (entity != null && EntityCommand.duplicate.isFor(entity) && canAdd) {
      _add(_copyOf(entity));
    }
    _report();
    _publish();
  }

  /// Flips the selected host content left to right.
  void flip() {
    if (!_takesCommand()) return;
    final entity = selected;
    if (entity is EditEntity$Host) {
      final placement = entity.placement;
      _replace(
        entity.withPlacement(placement.copyWith(mirrored: !placement.mirrored)),
      );
      _report();
    }
    _publish();
  }

  /// Brings the selected entity in front of the others.
  void bringForward() {
    final id = _selected;
    if (id == null || !_takesCommand()) return;
    _raise(id);
    if (_edit == null) _report();
    _publish();
  }

  /// Takes [part] as it is, from a history or a cancelled tool: at once,
  /// without a step, dropping what is going on. The selection stays while its
  /// entity does.
  void restore(EntitiesPart? part) {
    _drop();
    _edit = null;
    _entities = [...?part?.entities];
    if (selected == null) _selected = null;
    _reported = _part;
    _publish();
  }

  // --- Commands: texts --------------------------------------------------------

  /// Starts to edit the selected text in place, or the text [id].
  void startEdit([EntityId? id]) {
    if (_edit != null && (id ?? _selected) == _edit!.id) return;
    if (!_takesCommand()) return;
    if (_find(id ?? _selected) case final EditEntity$Text text) {
      _startEdit(text);
      _report();
    }
    _publish();
  }

  /// The text being edited says [text] now, with [pictures] inside it, and
  /// [selection] in it is what [editSelection] says from now on: behind what
  /// changed when null. A large paste makes its letters smaller
  /// ([EntitiesPolicy.pasteFit]).
  void editText(
    String text, {
    Iterable<InlinePicture> pictures = const [],
    TextRange? selection,
  }) {
    final edited = selected;
    final edit = _edit;
    if (edit == null || edited is! EditEntity$Text) return;
    edit.selection = selection ?? _behindChange(edited.text, text);
    final next = edited.copyWith(text: text, pictures: pictures);
    final isPaste =
        text.length - edited.text.length >= _policy.pasteFit.leastLetters;
    _replace(isPaste ? _fitted(next) : next);
    _publish();
  }

  static TextRange _behindChange(String before, String after) {
    final most = math.min(before.length, after.length);
    var same = 0;
    while (same < most &&
        before[before.length - 1 - same] == after[after.length - 1 - same]) {
      same++;
    }
    return TextRange.collapsed(after.length - same);
  }

  /// What stands for a picture in the recipe's text when there are no letters
  /// that say it.
  static const String pictureText = EntityInlineText.placeholder;

  /// What is selected in the text being edited, or where the caret is, in the
  /// recipe's text: there a picture is as long as the letters it replaces.
  ///
  /// The field keeps it. Nobody is told of a change.
  TextRange get editSelection => _edit?.selection ?? TextRange.empty;
  set editSelection(TextRange selection) => _edit?.selection = selection;

  /// Types [text] into the text being edited, at the caret or in place of what
  /// is selected: what a panel of emoji does. With [picture] it is the host's
  /// picture of that name, one character of the text; [text] is then what it
  /// says where there are only letters ([pictureText] when nothing does).
  void insert(String text, {HostContentKey? picture}) {
    if (text.isEmpty) return;
    _type(
      picture == null
          ? EntityInlineText.letters(text)
          : EntityInlineText.picture(replaces: text, content: picture),
    );
  }

  /// Takes away what is selected in the text being edited, or the character
  /// before the caret.
  void deleteBack() => _type(EntityInlineText.letters(''), deletes: true);

  void _type(EntityInlineText piece, {bool deletes = false}) {
    final edited = selected;
    if (_edit == null || edited is! EditEntity$Text) return;
    final inline = EntityInlineText.of(edited);
    final TextRange(:start, :end) = editSelection;
    final to = inline.placeOf(end);
    var from = inline.placeOf(start);
    if (deletes && from == to) {
      if (from == 0) return;
      final isPicture = inline.pictures.any((one) => one.offset == from - 1);
      from -= isPicture
          ? 1
          : inline.text.substring(0, from).characters.last.length;
    }
    final next = inline.replaced(from, to, piece);
    final (text, pictures) = next.inRecipe;
    editText(
      text,
      pictures: pictures,
      selection: TextRange.collapsed(
        next.placeInRecipe(from + piece.text.length),
      ),
    );
  }

  /// What was last copied out of a text here, as its letters say it and with
  /// its pictures: a paste of the same letters brings the pictures back. The
  /// field keeps it.
  ({String text, List<InlinePicture> pictures})? copied;

  /// Whether the text being edited should have the on-screen keyboard. True at
  /// the start of every edit.
  ///
  /// The field follows it and keeps its focus and its caret either way, so a
  /// panel can take the keyboard's place and give it back.
  ValueListenable<bool> get wantsKeyboard => _wantsKeyboard;

  /// Asks for the on-screen keyboard.
  void showKeyboard() => _wantsKeyboard.value = true;

  /// Puts the on-screen keyboard away; the edit goes on.
  void hideKeyboard() => _wantsKeyboard.value = false;

  /// Keeps what was typed: one step. A text left empty is taken away.
  void commitEdit() {
    if (_edit == null) return;
    _endEdit();
    _report();
    _publish();
  }

  /// Drops what was typed or chosen since the edit began; a new text goes.
  void cancelEdit() {
    final edit = _edit;
    if (edit == null) return;
    _edit = null;
    if (edit.before case final before?) {
      _replace(before);
    } else {
      _remove(edit.id);
    }
    _publish();
  }

  /// Changes how the selected text looks, and how the next one will.
  ///
  /// One step each; while a text is edited, a part of that step. A control
  /// that is dragged passes [isDone] false until it is let go. [keepsMenu]
  /// leaves an open menu open, for an entry of it that may be chosen again.
  void restyle({
    EntityTextStyle? style,
    EditColor? color,
    TypefaceKey? typeface,
    EntityTextAlign? align,
    double? size,
    bool isDone = true,
    bool keepsMenu = false,
  }) {
    final menu = keepsMenu ? _menu : null;
    if (!_takesCommand()) return;
    _menu = menu;
    final fontSize = size == null ? null : _textSize(size);
    _look = _look.copyWith(
      style: style,
      color: color,
      typeface: typeface,
      align: align,
      size: fontSize,
    );
    if (color != null) {
      _hasChosenColor = true;
      if (isDone) unawaited(_colors.keep(ColorMemory.text, color));
    }
    if (selected case final EditEntity$Text text) {
      _replace(
        text.copyWith(
          style: style,
          color: color,
          typeface: typeface,
          align: align,
          size: fontSize,
        ),
      );
      if (isDone && _edit == null) _report();
    }
    _publish();
  }

  /// Gives the selected text the next of the policy's styles, or the next
  /// text when none is selected.
  void nextStyle() {
    final styles = _policy.textStyles;
    if (styles.isEmpty) return;
    final now = switch (selected) {
      EditEntity$Text(:final style) => style,
      _ => _look.style,
    };
    restyle(style: styles[(styles.indexOf(now) + 1) % styles.length]);
  }

  /// Gives the selected text, or the next one, the next of the sides its lines
  /// can stand at. An open menu stays, so that it can be done again.
  void nextAlign() {
    const sides = EntityTextAlign.values;
    final now = switch (selected) {
      EditEntity$Text(:final align) => align,
      _ => _look.align,
    };
    restyle(align: sides[(now.index + 1) % sides.length], keepsMenu: true);
  }

  // --- The canvas -------------------------------------------------------------

  /// See [CanvasTool.viewChanged]. A gesture ends where it is; leaving the
  /// canvas also keeps what was typed.
  @override
  void viewChanged(CanvasView? view) {
    if (view == _view) return;
    _finish();
    _view = view;
    _guides.clear();
    if (view == null) {
      _menu = null;
      _endEdit();
      _report();
    }
    _publish();
  }

  @override
  void advance(Duration elapsed) {
    if (!_needsFrames.value) return;
    _advancePress(elapsed);
    _advanceGesture(elapsed);
    _advanceGuides(elapsed);
    _publish();
  }

  // --- Pointers ---------------------------------------------------------------

  // Taken, but what they do from here on means nothing.
  final Set<int> _ignored = {};
  _Press? _press;
  _Gesture? _gesture;
  ({EntityId id, Duration time})? _lastTap;

  /// A pointer came down. Returns whether the entities took it.
  ///
  /// One on an entity or a handle is taken. While something is selected every
  /// pointer is: a tap beside it deselects and does nothing else, and two
  /// fingers anywhere move it. With nothing selected, one beside the entities
  /// and a second finger are the canvas's.
  @override
  bool pointerDown(CanvasPointer pointer) {
    final CanvasPointer(:id, :position) = pointer;
    if (_view == null || !position.isFinite) return false;
    _pointWith(pointer);
    if (_gesture?.isEnding ?? false) _land();

    final isTaken = _menu != null
        // The touch that closes a menu does nothing else.
        ? _ignoreWhile(() => _menu = null, id)
        : pointer.isSecondary
        ? _secondaryDown(id, position)
        : _press == null && _gesture == null
        ? _firstDown(id, position)
        : _nextDown(id, position);
    _publish();
    return isTaken;
  }

  bool _ignoreWhile(VoidCallback action, int pointer) {
    action();
    return _ignored.add(pointer);
  }

  bool _secondaryDown(int pointer, Offset position) {
    if (!_policy.menuOn.contains(EntityMenuTrigger.secondary)) return false;
    if (_press != null || _gesture != null) return _ignored.add(pointer);
    final hit = _hit(position);
    if (hit == null || hit == _edit?.id) return false;
    _select(hit);
    _report();
    _openMenu(position);
    return _ignored.add(pointer);
  }

  bool _firstDown(int pointer, Offset position) {
    final edit = _edit;
    final onHandle = edit == null && _isOnHandle(position);
    final hit = onHandle ? _selected : _hit(position);
    if (edit != null && hit == edit.id) return _ignored.add(pointer);
    if (hit == null && _selected == null) return false;
    _press = _Press(
      pointer: pointer,
      origin: position,
      // While a text is edited any place beside it ends the edit.
      target: edit == null ? hit : null,
      onHandle: onHandle,
      hold:
          edit == null &&
              hit != null &&
              !onHandle &&
              _policy.menuOn.contains(EntityMenuTrigger.hold)
          ? _policy.longPress
          : null,
    );
    return true;
  }

  bool _nextDown(int pointer, Offset position) {
    final (gesture, press) = (_gesture, _press);
    if (gesture != null) {
      if (gesture.grip != EntityGrip.drag) return _ignored.add(pointer);
      gesture
        ..grip = EntityGrip.pinch
        ..pointers[pointer] = position
        ..rebase();
      return true;
    }
    if (press!.isSpent || press.onHandle) return _ignored.add(pointer);
    final id = _selected;
    if (id == null || _edit != null) return false;
    _press = null;
    _startGesture(id, EntityGrip.pinch, {
      press.pointer: press.position,
      pointer: position,
    });
    return true;
  }

  @override
  void pointerMove(CanvasPointer pointer) {
    final CanvasPointer(:id, :position) = pointer;
    if (!position.isFinite) return;
    final press = _press;
    if (press != null && press.pointer == id) {
      press.position = position;
      if (press.isSpent) return;
      final way = position - press.origin;
      final slop = press.onHandle ? _policy.handleSlop : _policy.dragSlop;
      if (way.distance <= slop) return;
      final target = press.target;
      if (target == null) {
        // A drag beside the selection is no gesture of anything here.
        _select(null);
        _report();
        press.isSpent = true;
      } else {
        _press = null;
        _startGesture(
          target,
          press.onHandle ? EntityGrip.handle : EntityGrip.drag,
          {
            id: press.onHandle
                ? press.origin
                : press.origin + way * (slop / way.distance),
          },
        );
      }
    }
    final gesture = _gesture;
    if (gesture != null && gesture.pointers.containsKey(id)) {
      gesture.pointers[id] = position;
      _followPointers(gesture, pointer);
    }
    _publish();
  }

  @override
  void pointerUp(CanvasPointer pointer) {
    final id = pointer.id;
    if (_ignored.remove(id)) return;
    if (_press case final press? when press.pointer == id) {
      _press = null;
      if (!press.isSpent) _tap(press, pointer.time);
    }
    final gesture = _gesture;
    if (gesture != null && gesture.pointers.remove(id) != null) {
      if (gesture.pointers.isEmpty) {
        _endGesture(gesture);
      } else {
        gesture
          ..grip = EntityGrip.drag
          ..rebase();
      }
    }
    _publish();
  }

  @override
  void pointerCancel(int pointer) {
    if (_ignored.remove(pointer)) return;
    if (_press?.pointer == pointer) _press = null;
    final gesture = _gesture;
    if (gesture != null && gesture.pointers.remove(pointer) != null) {
      _ignored.addAll(gesture.pointers.keys);
      _gesture = null;
      _entities = gesture.before;
      _selected = gesture.selectedBefore;
    }
    _publish();
  }

  void _tap(_Press press, Duration time) {
    final target = press.target;
    final last = _lastTap;
    _lastTap = null;
    if (target == null) {
      _select(null);
      _report();
      return;
    }
    // A handle is a part of the selected entity.
    final wasSelected = target == _selected;
    _select(target);
    _report();
    if (_policy.doubleTapEdits) {
      final text = _find(target);
      if (text is EditEntity$Text &&
          last?.id == target &&
          time - last!.time <= _doubleTap) {
        _startEdit(text);
        return;
      }
      _lastTap = (id: target, time: time);
    }
    if (wasSelected && _policy.menuOn.contains(EntityMenuTrigger.tap)) {
      _openMenu(null);
    }
  }

  void _advancePress(Duration elapsed) {
    final press = _press;
    final hold = press?.hold;
    if (press == null || press.isSpent || hold == null) return;
    press.hold = hold - elapsed;
    if (hold > elapsed) return;
    press.isSpent = true;
    _select(press.target);
    _report();
    _pending.add(const EntitiesEvent$Haptic(EntityHaptic.longPress));
    _openMenu(null);
  }

  // A finger needs what a mouse does not. Not in the middle of something:
  // another policy would end it.
  void _pointWith(CanvasPointer pointer) {
    final next = _environment?.pointedWith(pointer.kind);
    if (next == null || _press != null || _gesture != null) return;
    _environment = next;
    _follow(EntitiesPolicy.forEnvironment(next));
  }

  /// The cursor over a handle or an entity.
  @override
  MouseCursor hover(CanvasPointer? pointer) {
    if (pointer == null || _view == null) return MouseCursor.defer;
    _pointWith(pointer);
    if (_edit == null && _isOnHandle(pointer.position)) {
      return SystemMouseCursors.grab;
    }
    return switch (_hit(pointer.position)) {
      null => MouseCursor.defer,
      final id when id == _edit?.id => SystemMouseCursors.text,
      _ => SystemMouseCursors.move,
    };
  }

  /// A trackpad gesture moves, scales and turns the selected entity; without
  /// one it is the canvas's.
  @override
  bool startTransform(Offset focus) {
    final id = _selected;
    if (_view == null || id == null || _edit != null) return false;
    if (_press != null || !focus.isFinite || !_takesCommand()) return false;
    _startGesture(id, EntityGrip.pinch, {});
    _publish();
    return true;
  }

  @override
  void updateTransform({
    Offset pan = Offset.zero,
    double scale = 1,
    double rotation = 0,
  }) {
    final gesture = _gesture;
    if (gesture == null || gesture.isEnding || gesture.pointers.isNotEmpty) {
      return;
    }
    if (!pan.isFinite || !scale.isFinite || scale <= 0 || !rotation.isFinite) {
      return;
    }
    _transform(
      gesture,
      pan: pan,
      factor: scale,
      turn: rotation * 180 / math.pi,
    );
    _publish();
  }

  @override
  void endTransform() {
    final gesture = _gesture;
    if (gesture == null || gesture.isEnding || gesture.pointers.isNotEmpty) {
      return;
    }
    _endGesture(gesture);
    _publish();
  }

  // --- Moving an entity -------------------------------------------------------

  void _startGesture(EntityId id, EntityGrip grip, Map<int, Offset> pointers) {
    final before = [..._entities];
    final selectedBefore = _selected;
    _select(id);
    final entity = _find(id)!;
    final box = _boxOf(entity);
    final snapping = _policy.snapping;
    final width = _shown.result.width;
    final reach = math.max(snapping.reach, snapping.reachShare * width);
    CanvasSnapTrack<EntityGuide> side(
      double value,
      Map<EntityGuide, double> places,
    ) => CanvasSnapTrack(
      value,
      places,
      reach: reach,
      release: reach * snapping.releaseFactor,
      maxSpeed: snapping.maxSpeedShare * width,
      dwell: snapping.dwell,
      ease: snapping.ease,
      rest: snapping.rest,
      startsHeld: snapping.startsHeld,
    );
    _gesture = _Gesture(
      id: id,
      grip: grip,
      pointers: pointers,
      center: box.center,
      degrees: box.degrees,
      scale: entity.placement.scale,
      before: before,
      selectedBefore: selectedBefore,
      x: side(box.center.dx, _placesAcross(box)),
      y: side(box.center.dy, _placesDown(box)),
      angle: CanvasSnapTrack(
        box.degrees,
        _anglesNear(box.degrees),
        reach: snapping.angleReach,
        release: snapping.angleRelease,
        maxSpeed: snapping.maxTurnSpeed,
        dwell: snapping.dwell,
        ease: snapping.ease,
        rest: snapping.rest,
        startsHeld: snapping.startsHeld,
      ),
    )..rebase();
  }

  void _followPointers(_Gesture gesture, CanvasPointer pointer) {
    final time = pointer.time;
    switch (gesture.grip) {
      case EntityGrip.drag:
        _transform(gesture, pan: gesture.focus - gesture.baseFocus, time: time);
      case EntityGrip.pinch:
        _transform(
          gesture,
          pan: gesture.focus - gesture.baseFocus,
          factor: gesture.span / gesture.baseSpan,
          turn: gesture.turned(),
          time: time,
        );
      case EntityGrip.handle:
        final turn = gesture.turned();
        final step = pointer.isConstrained ? _policy.handleStep : null;
        _transform(
          gesture,
          factor: step == null
              ? gesture.span / gesture.baseSpan
              : gesture.scale / gesture.baseScale,
          turn: step == null
              ? turn
              : ((gesture.baseDegrees + turn) / step).round() * step -
                    gesture.baseDegrees,
          snaps: step == null,
          time: time,
        );
    }
  }

  // Everything since the gesture's base, so that a scale stopped at its limit
  // comes back where it went.
  void _transform(
    _Gesture gesture, {
    Offset pan = Offset.zero,
    double factor = 1,
    double turn = 0,
    bool snaps = true,
    Duration time = Duration.zero,
  }) {
    final (center, degrees) = (gesture.center, gesture.degrees);
    final asked = gesture.baseScale * factor;
    final scale = asked.clamp(_policy.minScale, _policy.maxScale).toDouble();
    gesture
      ..center = gesture.baseCenter + pan
      ..degrees = gesture.baseDegrees + turn
      ..scale = scale;
    if ((asked != scale) != gesture.isAtLimit) {
      gesture.isAtLimit = !gesture.isAtLimit;
      if (gesture.isAtLimit) {
        _pending.add(const EntitiesEvent$Haptic(EntityHaptic.limit));
      }
    }

    final seconds = (time - gesture.time).inMicroseconds / 1e6;
    gesture.time = time;
    double speed(double from, double to) =>
        seconds > 0 ? (to - from) / seconds : 0;
    final isCatching =
        snaps &&
        (gesture.grip != EntityGrip.pinch || _policy.snapping.whilePinching);

    var isCaught = false;
    if (gesture.grip != EntityGrip.drag) {
      isCaught = gesture.angle.moveTo(
        gesture.degrees,
        isCatching
            ? _anglesNear(gesture.degrees, gesture.angle.held)
            : const {},
        speed: speed(degrees, gesture.degrees),
      );
    }
    if (gesture.grip != EntityGrip.handle) {
      _apply(gesture);
      final box = _boxOf(_find(gesture.id)!);
      final byX = gesture.x.moveTo(
        gesture.center.dx,
        isCatching ? _placesAcross(box) : const {},
        speed: speed(center.dx, gesture.center.dx),
      );
      final byY = gesture.y.moveTo(
        gesture.center.dy,
        isCatching ? _placesDown(box) : const {},
        speed: speed(center.dy, gesture.center.dy),
      );
      isCaught = isCaught || byX || byY;
    }
    if (isCaught) {
      _pending.add(const EntitiesEvent$Haptic(EntityHaptic.snap));
    }
    _apply(gesture);
  }

  void _advanceGesture(Duration elapsed) {
    final gesture = _gesture;
    if (gesture == null) return;
    final byX = gesture.x.advance(elapsed);
    final byY = gesture.y.advance(elapsed);
    final byAngle = gesture.angle.advance(elapsed);
    if (byX || byY || byAngle) {
      _pending.add(const EntitiesEvent$Haptic(EntityHaptic.snap));
    }
    if (gesture.isEnding && !gesture.isEasing) {
      _land();
    } else {
      _apply(gesture);
    }
  }

  void _endGesture(_Gesture gesture) {
    gesture
      ..isEnding = true
      ..x.letGo()
      ..y.letGo()
      ..angle.letGo();
    if (!gesture.isEasing) _land();
  }

  // Puts the entity where its gesture ends.
  void _land() {
    final gesture = _gesture!;
    _gesture = null;
    _ignored.addAll(gesture.pointers.keys);
    _place(gesture, Offset(gesture.x.end, gesture.y.end), gesture.angle.end);
    _report();
  }

  void _apply(_Gesture gesture) => _place(
    gesture,
    Offset(gesture.x.value, gesture.y.value),
    gesture.angle.value,
  );

  void _place(_Gesture gesture, Offset center, double degrees) {
    final entity = _find(gesture.id)!;
    _replace(
      entity.withPlacement(
        _placementAt(
          center,
          degrees,
          scale: gesture.scale,
          mirrored: entity.placement.mirrored,
        ),
      ),
    );
  }

  // Where the middle of an entity may snap to, left to right.
  Map<EntityGuide, double> _placesAcross(EntityBox box) {
    final result = _shown.result;
    final edges = _policy.snapping.edges;
    final half = box.bounds.width / 2;
    return {
      EntityGuide.centerX: result.center.dx,
      if (edges != null) ...{
        EntityGuide.left: result.left + edges.width + half,
        EntityGuide.right: result.right - edges.width - half,
      },
    };
  }

  Map<EntityGuide, double> _placesDown(EntityBox box) {
    final result = _shown.result;
    final edges = _policy.snapping.edges;
    final half = box.bounds.height / 2;
    return {
      EntityGuide.centerY: result.center.dy,
      if (edges != null) ...{
        EntityGuide.top: result.top + edges.height + half,
        EntityGuide.bottom: result.bottom - edges.height - half,
      },
    };
  }

  // The snapping angles around [degrees], by their number, and [held].
  Map<int, double> _anglesNear(double degrees, [int? held]) {
    final step = _policy.snapping.angleStep;
    final below = (degrees / step).floor();
    return {
      for (final number in {below, below + 1, ?held}) number: number * step,
    };
  }

  // --- Guide lines ------------------------------------------------------------

  final Map<EntityGuide, EntityGuideLine> _guides = {};

  // The lines of what holds the entity now, whole.
  Map<EntityGuide, EntityGuideLine> get _heldGuides {
    final gesture = _gesture;
    if (gesture == null || gesture.isEnding) return const {};
    final result = _shown.result;
    final edges = _policy.snapping.edges ?? Size.zero;
    EntityGuideLine across(EntityGuide guide, double y) => EntityGuideLine(
      guide,
      from: Offset(result.left, y),
      to: Offset(result.right, y),
      opacity: 1,
    );
    EntityGuideLine down(EntityGuide guide, double x) => EntityGuideLine(
      guide,
      from: Offset(x, result.top),
      to: Offset(x, result.bottom),
      opacity: 1,
    );
    return {
      for (final guide in [
        if (gesture.grip != EntityGrip.handle) ...[
          gesture.x.held,
          gesture.y.held,
        ],
        if (gesture.grip != EntityGrip.drag && gesture.angle.isCaught)
          EntityGuide.angle,
      ].nonNulls)
        guide: switch (guide) {
          EntityGuide.centerX => down(guide, result.center.dx),
          EntityGuide.left => down(guide, result.left + edges.width),
          EntityGuide.right => down(guide, result.right - edges.width),
          EntityGuide.centerY => across(guide, result.center.dy),
          EntityGuide.top => across(guide, result.top + edges.height),
          EntityGuide.bottom => across(guide, result.bottom - edges.height),
          EntityGuide.angle => () {
            final center = Offset(gesture.x.value, gesture.y.value);
            final half = Offset.fromDirection(
              gesture.angle.end * math.pi / 180,
              result.longestSide / 2,
            );
            return EntityGuideLine(
              guide,
              from: center - half,
              to: center + half,
              opacity: 1,
            );
          }(),
        },
    };
  }

  void _advanceGuides(Duration elapsed) {
    final held = _heldGuides;
    final step = elapsed.inMicroseconds / _guideFade.inMicroseconds;
    for (final guide in {..._guides.keys, ...held.keys}) {
      final line = held[guide] ?? _guides[guide]!;
      final before = _guides[guide]?.opacity ?? 0;
      final opacity = held.containsKey(guide)
          ? math.min(1, before + step).toDouble()
          : before - step;
      if (opacity <= 0) {
        _guides.remove(guide);
      } else {
        _guides[guide] = EntityGuideLine(
          guide,
          from: line.from,
          to: line.to,
          opacity: opacity,
        );
      }
    }
  }

  // --- Ending what goes on ----------------------------------------------------

  // Whether a command may run now: not under a moving finger. It ends the
  // rest, but an edit of a text, which some commands belong to.
  bool _takesCommand() {
    if (_isDisposed) return false;
    final gesture = _gesture;
    if (gesture != null && !gesture.isEnding) return false;
    _finish();
    return true;
  }

  // Ends what is going on where it would end, at once.
  void _finish() {
    if (_press case final press?) {
      _press = null;
      _ignored.add(press.pointer);
    }
    if (_gesture != null) _land();
    _menu = null;
  }

  // Forgets what is going on.
  void _drop() {
    if (_press case final press?) _ignored.add(press.pointer);
    if (_gesture case final gesture?) _ignored.addAll(gesture.pointers.keys);
    _press = null;
    _gesture = null;
    _menu = null;
    _guides.clear();
  }

  // --- The list ---------------------------------------------------------------

  EditEntity? _find(EntityId? id) {
    for (final entity in _entities) {
      if (entity.id == id) return entity;
    }
    return null;
  }

  void _replace(EditEntity entity) {
    final index = _entities.indexWhere((other) => other.id == entity.id);
    _entities = [..._entities]..[index] = entity;
  }

  void _add(EditEntity entity) {
    _entities = [..._entities, entity];
    _selected = entity.id;
  }

  void _remove(EntityId id) {
    _entities = [
      for (final entity in _entities)
        if (entity.id != id) entity,
    ];
    if (_selected == id) _selected = null;
  }

  void _raise(EntityId id) {
    if (_entities.last.id == id) return;
    final entity = _find(id)!;
    _entities = [
      for (final other in _entities)
        if (other.id != id) other,
      entity,
    ];
  }

  void _select(EntityId? id) {
    if (id == _selected && (_edit == null || _edit!.id == id)) return;
    _endEdit();
    _selected = id;
    if (id != null && _policy.raisesOnSelect) _raise(id);
  }

  void _openMenu(Offset? at) {
    final entity = selected;
    if (entity == null || _edit != null) return;
    final isTopmost = _entities.last.id == entity.id;
    final commands = [
      for (final command in switch (entity) {
        EditEntity$Text() => _policy.textMenu ?? _policy.menu,
        _ => _policy.menu,
      })
        if (command.isFor(entity) &&
            !(command == EntityCommand.bringForward && isTopmost) &&
            !(command == EntityCommand.duplicate && !canAdd))
          command,
    ];
    if (commands.isEmpty) return;
    _menu = EntityMenu(entity: entity.id, commands: commands, at: at);
  }

  void _beginEdit(EntityId id, EditEntity$Text? before) {
    _edit = _Edit(id, before);
    _wantsKeyboard.value = true;
  }

  void _startEdit(EditEntity$Text text) {
    _select(text.id);
    _beginEdit(text.id, text);
  }

  void _endEdit() {
    final edit = _edit;
    if (edit == null) return;
    _edit = null;
    if (_isBlank(_find(edit.id))) _remove(edit.id);
  }

  // In the letters' size that lets it be as high as a paste may.
  EditEntity$Text _fitted(EditEntity$Text text) {
    final EntityPasteFit(:heightShare, :step) = _policy.pasteFit;
    final most =
        _visible.height * heightShare / (_shown.scale * text.placement.scale);
    final least = math.min(text.size, _policy.textSizesOn(source).least);
    var size = text.size;
    var fitted = text;
    for (
      var height = _sizeOf(text).height;
      height > most && size > least;
      height = _sizeOf(fitted).height
    ) {
      size = math.max(least, size * (step ?? most / height));
      fitted = text.copyWith(size: size);
      if (step == null) break;
    }
    return fitted;
  }

  static bool _isBlank(EditEntity? entity) =>
      entity is EditEntity$Text && entity.text.trim().isEmpty;

  EntityId _newId() {
    while (true) {
      final id = EntityId('e${++_lastId}');
      if (_find(id) == null) return id;
    }
  }

  // Beside the original; back over it when that would leave the picture.
  EditEntity _copyOf(EditEntity entity) {
    final box = _boxOf(entity);
    final step = _step;
    final beside = box.center + step;
    final placement = _placementAt(
      _shown.result.contains(beside) ? beside : box.center - step,
      box.degrees,
      scale: entity.placement.scale,
      mirrored: entity.placement.mirrored,
    );
    final id = _newId();
    return switch (entity) {
      EditEntity$Text() => EditEntity$Text(
        id: id,
        placement: placement,
        text: entity.text,
        pictures: entity.pictures,
        style: entity.style,
        color: entity.color,
        typeface: entity.typeface,
        align: entity.align,
        size: entity.size,
        maxWidth: entity.maxWidth,
      ),
      EditEntity$Host() => EditEntity$Host(
        id: id,
        placement: placement,
        content: entity.content,
        hint: entity.hint,
        baseSize: entity.baseSize,
        animated: entity.animated,
      ),
      EditEntity$Photo() => EditEntity$Photo(
        id: id,
        placement: placement,
        asset: entity.asset,
        baseSize: entity.baseSize,
      ),
    };
  }

  // The middle of what is in view, or the next free place from there, for an
  // entity of [scale] when all of the picture is in view.
  EntityPlacement _newPlacement(double scale) {
    final step = _step;
    final visible = _visible;
    var center = visible.center;
    bool isTaken(Offset place) => _entities.any(
      (entity) => (_boxOf(entity).center - place).distance < step.dx / 2,
    );
    while (isTaken(center) && visible.contains(center + step)) {
      center += step;
    }
    final share = visible.width / (source.width * _shown.scale);
    return _placementAt(
      center,
      0,
      scale: (scale * share)
          .clamp(_policy.minScale, _policy.maxScale)
          .toDouble(),
      mirrored: _isViewMirrored,
    );
  }

  double _textSize(double size) {
    final (:least, :most, first: _) = _policy.textSizesOn(source);
    return size.clamp(least, most).toDouble();
  }

  // --- Between the canvas and the picture -------------------------------------

  // Commands work without a canvas: then the whole picture is in view, a
  // logical pixel for each of its own.
  CanvasView get _shown => _view ?? _wholePicture;
  late final CanvasView _wholePicture = () {
    final size = Size(source.width.toDouble(), source.height.toDouble());
    return CanvasView(
      size: size,
      area: Offset.zero & size,
      result: Offset.zero & size,
      matrix: Float64List(16)
        ..[0] = 1
        ..[5] = 1
        ..[10] = 1
        ..[15] = 1,
    );
  }();

  // The part of the result on screen.
  Rect get _visible {
    final view = _shown;
    final visible = view.result.intersect(view.area);
    return visible.width > 0 && visible.height > 0 ? visible : view.result;
  }

  Offset get _step {
    final step = _visible.width * _policy.stepShare;
    return Offset(step, step);
  }

  bool get _isViewMirrored {
    final matrix = _shown.matrix;
    return matrix[0] * matrix[5] - matrix[1] * matrix[4] < 0;
  }

  // The view mirrors the picture first and turns it then, so under a mirrored
  // one an entity's own turn is seen the other way round.
  double get _viewDegrees {
    final matrix = _shown.matrix;
    final sign = _isViewMirrored ? -1 : 1;
    return math.atan2(sign * matrix[1], sign * matrix[0]) * 180 / math.pi;
  }

  double _seen(EditAngle angle) =>
      _viewDegrees + (_isViewMirrored ? -angle.degrees : angle.degrees);

  EntityPlacement _placementAt(
    Offset center,
    double degrees, {
    required double scale,
    required bool mirrored,
  }) {
    final place = _shown.toSource(center);
    final turn = degrees - _viewDegrees;
    return EntityPlacement(
      center: SourcePoint(place.dx, place.dy),
      scale: scale,
      angle: EditAngle.degrees(_isViewMirrored ? -turn : turn),
      mirrored: mirrored,
    );
  }

  EntityBox _boxOf(EditEntity entity) {
    final EntityPlacement(:center, :scale, :angle, :mirrored) =
        entity.placement;
    final size = switch (entity) {
      EditEntity$Text() => _sizeOf(entity),
      EditEntity$Host(:final baseSize) => baseSize,
      EditEntity$Photo(:final baseSize) => baseSize,
    };
    final shown = _shown.scale * scale;
    return EntityBox(
      center: _shown.toCanvas(Offset(center.x, center.y)),
      size: Size(size.width * shown, size.height * shown),
      degrees: _seen(angle),
      scale: shown,
      isMirrored: mirrored != _isViewMirrored,
      inset: _policy.frameInset,
    );
  }

  SourceSize _sizeOf(EditEntity$Text text) {
    final seen = shown(text);
    return _measureText?.call(seen) ?? _painters.of(seen).size;
  }

  // Nearer to a handle than to the middle: a small entity can still be moved.
  bool _isOnHandle(Offset position) {
    final entity = selected;
    if (entity == null) return false;
    final box = _boxOf(entity);
    return [box.leftHandle, box.rightHandle].any(
      (handle) =>
          (position - handle).distance < (position - box.center).distance &&
          Rect.fromCenter(
            center: handle,
            width: _policy.handleExtent,
            height: _policy.handleExtent,
          ).contains(position),
    );
  }

  // The entity at [position]: the selected one first, its frame lies over the
  // others, then the one in front.
  EntityId? _hit(Offset position) {
    final least = _policy.handleExtent;
    for (final entity in [?selected, ..._entities.reversed]) {
      if (_boxOf(entity).contains(position, least: least)) return entity.id;
    }
    return null;
  }

  // --- Telling ----------------------------------------------------------------

  EntitiesPart? get _part {
    final part = EntitiesPart(_entities);
    return part.isIdentity ? null : part;
  }

  void _report() {
    final part = _part;
    if (part == _reported) return;
    _reported = part;
    _pending.add(EntitiesEvent$Step(part));
  }

  EntitiesPhase get _phase {
    if (_menu case final menu?) return EntitiesPhase$Menu(menu);
    if (_gesture case final gesture?) {
      return gesture.isEnding
          ? const EntitiesPhase$Settling()
          : EntitiesPhase$Moving(gesture.grip);
    }
    if (_edit case final edit?) {
      return EntitiesPhase$Editing(
        _find(edit.id)! as EditEntity$Text,
        isNew: edit.before == null,
      );
    }
    return const EntitiesPhase$Idle();
  }

  EntitiesState _buildState() => EntitiesState(
    look: _look,
    part: _part,
    selected: _selected,
    phase: _phase,
    isPicking: _isPicking,
  );

  EntitiesScene? _buildScene() {
    if (_view == null) return null;
    final entity = selected;
    return EntitiesScene(
      selection: entity == null ? null : _boxOf(entity),
      guides: [..._guides.values],
    );
  }

  void _publish() {
    if (_isDisposed) return;
    _scene.value = _buildScene();
    final press = _press;
    _needsFrames.value =
        _gesture != null ||
        _guides.isNotEmpty ||
        (press != null && press.hold != null && !press.isSpent);
    _state.value = _buildState();
    if (_pending.isEmpty) return;
    final events = [..._pending];
    _pending.clear();
    for (final event in events) {
      for (final listener in [..._listeners]) {
        listener(event);
      }
    }
  }
}

/// The text being edited, and what it was; null for a new one.
final class _Edit {
  _Edit(this.id, this.before)
    : selection = TextRange.collapsed(before?.text.length ?? 0);

  final EntityId id;
  final EditEntity$Text? before;
  TextRange selection;
}

/// A pointer that is down and has not moved anything.
final class _Press {
  _Press({
    required this.pointer,
    required this.origin,
    required this.target,
    required this.onHandle,
    required this.hold,
  }) : position = origin;

  final int pointer;
  final Offset origin;
  Offset position;

  /// The entity under it; null beside them all.
  final EntityId? target;

  final bool onHandle;

  /// What is left until it is a long press; null when it never is.
  Duration? hold;

  /// Whether it did what it does already.
  bool isSpent = false;
}

/// An entity in the user's hand, seen on the canvas: where the fingers ask it
/// to be, from the base they were last counted from.
final class _Gesture {
  _Gesture({
    required this.id,
    required this.grip,
    required this.pointers,
    required this.center,
    required this.degrees,
    required this.scale,
    required this.before,
    required this.selectedBefore,
    required this.x,
    required this.y,
    required this.angle,
  });

  final EntityId id;
  EntityGrip grip;

  /// The fingers, in order of arrival; none for a trackpad.
  final Map<int, Offset> pointers;

  Offset center;
  double degrees;
  double scale;

  /// What a cancelled gesture goes back to.
  final List<EditEntity> before;
  final EntityId? selectedBefore;

  final CanvasSnapTrack<EntityGuide> x;
  final CanvasSnapTrack<EntityGuide> y;
  final CanvasSnapTrack<int> angle;

  Offset baseFocus = Offset.zero;
  double baseSpan = 1;
  Offset baseCenter = Offset.zero;
  double baseDegrees = 0;
  double baseScale = 1;

  /// The last event's time, for speeds.
  Duration time = Duration.zero;

  bool isAtLimit = false;

  /// Whether the fingers are gone and it only eases to its place.
  bool isEnding = false;

  bool get isEasing => x.isEasing || y.isEasing || angle.isEasing;

  Offset get focus => switch (pointers.values.toList()) {
    [] => Offset.zero,
    [final one] => one,
    [final one, final other, ...] => Offset.lerp(one, other, 0.5)!,
  };

  // From the first finger to the second, or from the middle to a handle.
  Offset get _reach => switch (pointers.values.toList()) {
    [] => Offset.zero,
    [final one] => one - baseCenter,
    [final one, final other, ...] => other - one,
  };

  // Two fingers on one spot have no span to compare with.
  double get span => math.max(1, _reach.distance);

  double _direction = 0;
  double _turned = 0;

  /// The turn since the base, in degrees; past half a circle it goes on, so
  /// call it for every move.
  double turned() {
    final direction = _reach.direction;
    var step = direction - _direction;
    if (step > math.pi) step -= 2 * math.pi;
    if (step < -math.pi) step += 2 * math.pi;
    _direction = direction;
    _turned += step;
    return _turned * 180 / math.pi;
  }

  /// Counts from where the entity and the fingers are now.
  void rebase() {
    baseCenter = center;
    baseDegrees = degrees;
    baseScale = scale;
    baseFocus = focus;
    baseSpan = span;
    _direction = _reach.direction;
    _turned = 0;
  }
}
