import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/adjust/adjust.dart';
import 'package:mpx_editor/src/canvas/canvas.dart';
import 'package:mpx_editor/src/color/color.dart';
import 'package:mpx_editor/src/cutout/cutout.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/paint/paint.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/edit_entry_row.dart';
import 'package:mpx_editor/src/shell/edit_notice.dart';
import 'package:mpx_editor/src/shell/edit_policy.dart';
import 'package:mpx_editor/src/shell/edit_popups.dart';
import 'package:mpx_editor/src/shell/edit_slots.dart';
import 'package:mpx_editor/src/shell/edit_surface_state.dart';
import 'package:mpx_editor/src/shell/edit_switch_timing.dart';
import 'package:mpx_editor/src/shell/edit_typing_policy.dart';
import 'package:mpx_editor/src/shell/edit_video_controls.dart';
import 'package:mpx_editor/src/surface/surface.dart';
import 'package:mpx_editor/src/video/video.dart';

/// The edit surface without its widget: which tool is open, the way from one
/// to another, what may be done meanwhile, the questions before changes are
/// dropped, and the notices.
///
/// `EditSurface` shows it and gives it time. The buttons of a skin and the
/// bars of a host call it, not the [session], for everything that enters,
/// leaves or ends; what a tool itself does is commanded on its engine.
///
/// Each command says whether it was taken. One at the wrong time is dropped,
/// never queued: a burst of taps enters one tool and asks one question.
///
/// | | loading | outside, home | in a tool | on the way | popup up | finishing | failed |
/// | --- | --- | --- | --- | --- | --- | --- | --- |
/// | [enter] | | yes (1) | yes (2) | | | | |
/// | [accept] | | | yes (2) | | | | |
/// | [cancel] | | | yes | | | | |
/// | [undo], [redo] | | yes (2, 3) | yes (2, 3) | | | | |
/// | [delete], [duplicate], [flip] | | | yes (2, 4) | | | | |
/// | [paste] | | yes (2, 5) | yes (2, 5) | | | | |
/// | [openColours] | | | yes (6) | | | | |
/// | [done] | | yes (2) | | | | | |
/// | [close] | yes | yes | | | | | yes |
/// | [back] | yes | yes | yes | | yes | yes | yes |
///
/// 1. Not while a caption is typed ([isTyping]), and as 2.
/// 2. Not while a gesture runs, something settles, or the host is asked for
///    content, which refuses [cancel] too.
/// 3. Where the policy offers it ([offersUndo]).
/// 4. With something selected that it is for, and no text typed.
/// 5. Outside of the tools or while the user draws, where the host has a
///    [EditSlots.paste] and the brief its stickers, with no text typed and
///    nothing asked for already.
/// 6. While the user draws.
///
/// On the way nothing is taken, unless the way is one that may be interrupted
/// ([EditSwitchTiming.isInterruptible]): then [enter], and in a tool that is
/// where the way goes, [accept], [cancel] and [back] are. All of them go on
/// from where the parts are.
final class EditSurfaceController implements ValueListenable<EditSurfaceState> {
  /// Creates the surface of [session], which stays its maker's.
  ///
  /// [policy] and [canvasPolicy] are the platform's when null; `EditSurface`
  /// keeps the first one live. [memory] keeps the colours the user made: give
  /// the one the session has.
  EditSurfaceController({
    required this.session,
    this.slots = const EditSlots(),
    this.timing = const EditSwitchTiming(),
    EditPolicy? policy,
    EditCanvasPolicy? canvasPolicy,
    EditorMemory? memory,
  }) : policy = policy ?? EditPolicy.forEnvironment(session.policy.environment),
       _canvasPolicy =
           canvasPolicy ??
           EditCanvasPolicy.forEnvironment(session.policy.environment) {
    final EditPolicy(:colours, :recentColours) = this.policy;
    palette = ColorPalette(
      memory: ColorMemory(memory),
      presets: colours,
      recents: recentColours,
    );
    session.addListener(_follow);
    if (slots.textPanel != null) popups.addListener(_onPopup);
    if (session.value is EditSessionState$Loading) {
      unawaited(session.loaded.then((_) => _open()));
    } else {
      _open();
    }
  }

  /// How long a notice stays.
  static const Duration noticeTime = Duration(milliseconds: 2750);

  /// What is edited.
  final EditSession session;

  /// What the host puts into the surface.
  final EditSlots slots;

  final EditCanvasPolicy _canvasPolicy;

  /// How it behaves.
  EditPolicy policy;

  /// How long the way between tools takes; another one holds from the next
  /// way on.
  EditSwitchTiming timing;

  /// What an empty text shows ([EntitiesController.textHint]). `EditSurface`
  /// keeps it: the word is the skin's.
  String? get textHint => _textHint;
  String? _textHint;
  set textHint(String? hint) {
    _textHint = hint;
    if (_canvas != null) session.entities.textHint = hint;
  }

  /// Whether the user types into something of the host's, a caption: no tool
  /// is entered meanwhile. `EditSurface` keeps it for the host's bars; a host
  /// whose field lies elsewhere sets it.
  bool isTyping = false;

  /// Where the surface is in the tree, for a question of the host's
  /// ([EditSlots.confirmDiscard]). `EditSurface` keeps it; while there is none
  /// the skin asks.
  BuildContext? place;

  /// What is up over the surface. Every popup of a skin and of a host's bar
  /// belongs here, or it lies under the next prompt.
  final EditPopups popups = EditPopups();

  /// The colours one tap away, the same for the paint and the texts.
  late final ColorPalette palette;

  final ValueNotifier<EditSurfaceState> _state = ValueNotifier(
    const EditSurfaceState(),
  );
  final ValueNotifier<double> _bars = ValueNotifier(1);
  final ValueNotifier<double> _panel = ValueNotifier(0);
  final ValueNotifier<double> _picture = ValueNotifier(0);
  final ValueNotifier<bool> _needsFrames = ValueNotifier(false);
  final ValueNotifier<EditNotice?> _notice = ValueNotifier(null);
  final ValueNotifier<ColorSamples?> _samples = ValueNotifier(null);
  final ValueNotifier<bool> _isColoursOpen = ValueNotifier(false);
  final Completer<EditResult?> _ended = Completer();
  bool _isDisposed = false;

  EditCanvasController? _canvas;
  AdjustCanvas? _colours;

  // The way that is under way: where it goes, and for how long it has.
  EditTool? _next;
  bool _isBetweenTools = false;
  // The policy's answer when the item was opened; null until then.
  bool? _restsInCrop;
  Duration _elapsed = Duration.zero;
  // How much was there of each part when the movement began.
  double _barsFrom = 0;
  double _panelFrom = 0;
  double _pictureFrom = 0;

  // Between a command that asks and the user's answer, which a host may take
  // its time for without a popup of the surface's.
  bool _isAsking = false;
  // Between the wish to paste and the host's answer.
  bool _isPasting = false;
  // Between the wish to take a colour from the picture and the colour.
  Completer<EditColor?>? _sampling;
  Object? _failure;
  Timer? _noticeEnd;

  // --- What it is -------------------------------------------------------------

  @override
  EditSurfaceState get value => _state.value;

  /// The canvas the picture is on; null until the session is loaded.
  EditCanvasController? get canvas => _canvas;

  /// What the colour tools show over the picture and take fingers with; null
  /// until the session is loaded.
  AdjustCanvas? get colours => _colours;

  /// How much of the bars around the picture is there: the host's and the row
  /// of tools. 1 outside of the tools and in the [home], 0 inside of a tool.
  ValueListenable<double> get bars => _bars;

  /// How much of the open tool's bar and controls is there. 0 outside of the
  /// tools.
  ValueListenable<double> get panel => _panel;

  /// How far the picture is on its way into the open tool's frame, and how
  /// much is there of what the tool has over it. 0 outside of the tools.
  ValueListenable<double> get picture => _picture;

  /// Whether the way that is under way, or was the last, goes from one tool to
  /// another.
  bool get isBetweenTools => _isBetweenTools;

  /// Whether time moves something: while true, call [advance] every frame.
  ValueListenable<bool> get needsFrames => _needsFrames;

  /// The word to the user that is up now.
  ValueListenable<EditNotice?> get notice => _notice;

  /// The picture as it is seen, while a colour is taken from it; the surface
  /// shows an `Eyedropper` over it then.
  ValueListenable<ColorSamples?> get samples => _samples;

  /// Whether the colours are there in place of the brushes, where the skin
  /// keeps them on its bar: [openColours], and one level [back].
  ValueListenable<bool> get isColoursOpen => _isColoursOpen;

  /// Whether it is over: [ended] has completed.
  bool get isOver => _ended.isCompleted;

  /// Completes when the surface should go: with the session's result, or with
  /// null when there is none. An item that could not be opened is over once
  /// the user has seen that and closed it.
  Future<EditResult?> get ended => _ended.future;

  /// The tool the surface rests in, its bars around it: the crop, when the
  /// brief fixes the frame, which is then always on the picture, and where the
  /// policy says so ([EditPolicy.restsInCrop]); there a video without a crop
  /// rests in the first of its own tools. Null when it rests with no tool.
  EditTool? get home {
    final EditBrief(:frame, :tools) = session.brief;
    final restsInCrop = _restsInCrop ?? policy.restsInCrop;
    if (tools.contains(EditTool.frame)) {
      return frame.isLocked || restsInCrop ? EditTool.frame : null;
    }
    return restsInCrop && session.item is EditItem$Video
        ? toolsOf(EditMode.video).firstOrNull
        : null;
  }

  /// The tools of [mode] the user has, in the order of [EditTool]; empty when
  /// there is nothing to enter.
  List<EditTool> toolsOf(EditMode mode) => [
    for (final tool in EditTool.values)
      if (EditMode.of(tool) == mode && session.brief.tools.contains(tool)) tool,
  ];

  /// The quick controls of the video, which tell their words here; null for a
  /// photo, and until the session is loaded.
  EditVideoControls? get videoControls => _canvas == null
      ? null
      : EditVideoControls.of(session, slots: slots, onNotice: tell);

  /// Whether the edit has something [mode] made, for a mark on its button.
  bool hasEditsOf(EditMode mode) =>
      EditEntryRow.modesIn(session.recipe.value).contains(mode);

  /// Whether undo and redo are offered where the user is.
  bool get offersUndo => switch (policy.undo) {
    EditUndoScope.everywhere => true,
    EditUndoScope.paint => switch (value.mode) {
      EditMode.draw || EditMode.cutout => true,
      _ => false,
    },
  };

  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _state.removeListener(listener);

  /// Releases the surface: the [canvas], the [colours], the [palette] and the
  /// [popups].
  /// Dispose the [session] after it.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _noticeEnd?.cancel();
    session.removeListener(_follow);
    if (_canvas != null) {
      session.paint.removeEventListener(_onPaint);
      session.cutout
        ..removeEventListener(_onCutout)
        ..stopLooking();
      if (slots.textPanel != null) {
        session.entities.removeListener(_onEntities);
        session.entities.wantsKeyboard.removeListener(_onKeyboard);
      }
    }
    closeTextPanel();
    popups.dispose();
    _canvas?.dispose();
    _colours?.dispose();
    palette.dispose();
    _endSampling(null);
    if (!isOver) _ended.complete(null);
    _state.dispose();
    _bars.dispose();
    _panel.dispose();
    _picture.dispose();
    _needsFrames.dispose();
    _notice.dispose();
    _samples.dispose();
    _isColoursOpen.dispose();
  }

  // --- The session ------------------------------------------------------------

  void _open() {
    if (_isDisposed || session.value is! EditSessionState$Editing) return;
    final recipe = session.recipe.value!;
    _canvas = EditCanvasController(
      frame: EditFrame(recipe.source.size, recipe.geometry),
      policy: _canvasPolicy,
    );
    _colours = AdjustCanvas(session.adjust, source: recipe.source.size);
    session.entities.textHint = _textHint;
    session.paint.addEventListener(_onPaint);
    session.cutout.addEventListener(_onCutout);
    if (slots.textPanel != null) {
      session.entities.addListener(_onEntities);
      session.entities.wantsKeyboard.addListener(_onKeyboard);
    }
    if (slots.segmenter case final segmenter?
        when session.brief.tools.contains(EditTool.cutout)) {
      session.cutout.look(segmenter);
    }
    _restsInCrop = policy.restsInCrop;
    if (home case final home? when session.enter(home)) {
      _panel.value = 1;
      _picture.value = 1;
      _state.value = EditSurfaceState(tool: home, isHome: true);
      session.video?.happened(VideoPlaybackEvent.opened);
    }
    _syncTool();
    if (session.restored case final restored?
        when restored is! RestoredRecipe$Ready) {
      tell(EditNotice$NotRestored(restored));
    }
    unawaited(_lookForFace());
  }

  Future<void> _lookForFace() async {
    final ask = slots.hasFace;
    final item = session.item;
    if (ask == null || item is! EditItem$Photo) return;
    if (!session.brief.tools.contains(EditTool.adjust)) return;
    try {
      final hasFace = await ask(item.source);
      if (!_isDisposed) session.adjust.hasFace = hasFace;
    } on Object catch (error, stackTrace) {
      // The edit goes on without the one tool.
      EditOp.hostFailed.report(error, stackTrace, what: 'face');
    }
  }

  void _follow() {
    if (_isDisposed) return;
    switch (session.value) {
      case EditSessionState$Closed(:final result):
        _end(result);
      case EditSessionState$Editing(:final failure):
        if (failure != null && failure != _failure) {
          tell(EditNotice$NotFinished(failure));
        }
        _failure = failure;
        _syncTool();
      case EditSessionState$Finishing():
        _failure = null;
      case _:
        break;
    }
  }

  void _end(EditResult? result) {
    if (!isOver) _ended.complete(result);
  }

  void _onPaint(PaintEvent event) {
    if (event is PaintEvent$Full) tell(const EditNotice$PaintFull());
  }

  void _onCutout(CutoutEvent event) {
    switch (event) {
      case CutoutEvent$Full():
        tell(const EditNotice$PaintFull());
      case CutoutEvent$Failed():
        tell(const EditNotice$NotCutOut());
      case CutoutEvent$Step() || CutoutEvent$Picked():
        break;
    }
  }

  // The panel is the typed text's: it goes with the edit.
  void _onEntities() {
    if (!_isTypingText) closeTextPanel();
  }

  // The user tapped the text.
  void _onKeyboard() {
    if (session.entities.wantsKeyboard.value) _handOver();
  }

  void _onPopup() {
    if (popups.value case final popup? when !popup.keepsKeyboard) {
      closeTextPanel();
    }
  }

  bool get _isTypingText =>
      session.entities.value.phase is EntitiesPhase$Editing;

  bool _handOver() {
    final panel = slots.textPanel;
    if (panel == null || !panel.isOpen.value) return false;
    panel.close(toKeyboard: true);
    return true;
  }

  // Gives the canvas the tool of the session, as long as the surface shows
  // that one's mode: on the way out the old one stays on the picture.
  void _syncTool() {
    final tool = switch (session.value) {
      EditSessionState$Editing(:final tool) => tool,
      _ => null,
    };
    if (tool == null || EditMode.of(tool) != value.mode) return;
    if (tool != value.tool) {
      _state.value = EditSurfaceState(
        tool: tool,
        isHome: value.isHome,
        phase: value.phase,
      );
    }
    _canvas?.tool = value.mode == EditMode.colour
        ? _colours
        : session.canvasTool;
  }

  // --- Commands ---------------------------------------------------------------

  bool get _hasNothingUp =>
      !_isDisposed &&
      !isOver &&
      !_isAsking &&
      _sampling == null &&
      popups.value == null;

  bool get _isFree => _hasNothingUp && value.isResting;

  bool get _mayCommand => _isFree && session.value is EditSessionState$Editing;

  // Whether a tool may be entered or left now.
  bool get _mayGo =>
      _hasNothingUp &&
      (value.isResting || timing.isInterruptible) &&
      session.value is EditSessionState$Editing;

  // The tool the surface is in, or on its way to.
  EditTool? get _goal =>
      value.phase == EditSurfacePhase.leaving ? _next : value.tool;

  bool get _isInTool => _goal != null && !_isHome(_goal);

  /// Enters [tool], one of the brief's. Within the same [EditMode] it is there
  /// at once; else the way there runs first ([EditSurfaceState.phase]).
  bool enter(EditTool tool) {
    if (!_mayGo || isTyping || !session.enter(tool)) return false;
    closeColours();
    final mode = EditMode.of(tool);
    if (mode == EditMode.colour) {
      session.adjust.open(switch (tool) {
        EditTool.blur => AdjustSection.blur,
        EditTool.curves => AdjustSection.curves,
        _ => AdjustSection.tools,
      });
    }
    if (mode != _modeOf(_goal)) {
      _go(tool);
    } else if (value.phase == EditSurfacePhase.leaving) {
      _next = tool;
    }
    return true;
  }

  /// Leaves the tool and keeps what was done in it.
  bool accept() {
    if (!_mayGo || !_isInTool || !session.acceptTool()) return false;
    _goHome();
    return true;
  }

  /// Leaves the tool and drops what was done in it. Asks first where the
  /// policy says so and something was done; true then means it asks.
  bool cancel() {
    if (!_mayGo || !_isInTool) return false;
    if (session.entities.value.isPicking) return false;
    final state = session.value as EditSessionState$Editing;
    if (state.hasToolChanges && policy.asksOnToolCancel.contains(state.tool)) {
      unawaited(_ask(EditDiscardReason.tool, _cancelTool));
    } else {
      _cancelTool();
    }
    return true;
  }

  void _cancelTool() {
    if (session.cancelTool()) _goHome();
  }

  void _goHome() {
    if (home case final home?) session.enter(home);
    _go(home);
  }

  /// Takes the last step back, where undo is offered.
  bool undo() => _mayCommand && offersUndo && session.undo();

  /// Makes the last step that was taken back again, where undo is offered.
  bool redo() => _mayCommand && offersUndo && session.redo();

  /// Takes the selected shape, text or content of the host's away. False when
  /// nothing is selected.
  bool delete() => _command(
    shape: (paint) => paint.removeShape,
    entity: EntityCommand.delete,
    run: (entities) => entities.remove,
  );

  /// Adds a copy of what is selected. False when nothing is, or it cannot be
  /// had twice.
  bool duplicate() => _command(
    shape: (paint) =>
        paint.policy.duplicate == null ? null : paint.duplicateShape,
    entity: EntityCommand.duplicate,
    run: (entities) => entities.duplicate,
  );

  /// Mirrors the selected content of the host's. False when none is selected.
  bool flip() => _command(
    shape: (_) => null,
    entity: EntityCommand.flip,
    run: (entities) => entities.flip,
  );

  bool _command({
    required VoidCallback? Function(PaintController paint) shape,
    required EntityCommand entity,
    required VoidCallback Function(EntitiesController entities) run,
  }) {
    if (!_mayCommand || value.mode != EditMode.draw || _isTypingText) {
      return false;
    }
    final EditSession(:paint, :entities) = session;
    final command = switch (entities.selected) {
      final selected? when entity.isFor(selected) => run(entities),
      null when paint.value.shape != null => shape(paint),
      _ => null,
    };
    command?.call();
    return command != null;
  }

  /// Asks the host for what there is to paste ([EditSlots.paste]) and lays it
  /// over the picture. From outside of the tools the user draws once it is
  /// there; with nothing to paste all stays as it is. While the host is asked
  /// another request is dropped, and so is an answer that comes where nothing
  /// can be pasted any more.
  ///
  /// Returns whether it was taken, not whether something came.
  bool paste() {
    final ask = slots.paste;
    if (ask == null || !_mayPaste) return false;
    unawaited(_paste(ask));
    return true;
  }

  bool get _mayPaste =>
      _mayCommand &&
      !_isPasting &&
      !isTyping &&
      !_isTypingText &&
      !session.entities.value.isPicking &&
      session.brief.tools.contains(EditTool.stickers) &&
      (value.mode == EditMode.draw || !_isInTool);

  Future<void> _paste(
    Future<EntityPick?> Function(EditPasteRequest request) ask,
  ) async {
    _isPasting = true;
    final EntityPick? pick;
    try {
      pick = await ask(
        EditPasteRequest(
          context: (place?.mounted ?? false) ? place : null,
          addPhoto: session.addAsset,
        ),
      );
    } on Object catch (error, stackTrace) {
      // Nothing to paste; the edit goes on.
      EditOp.hostFailed.report(error, stackTrace, what: 'paste');
      return;
    } finally {
      _isPasting = false;
    }
    if (pick == null || !_mayPaste || !enter(EditTool.stickers)) return;
    session.entities.add(pick);
  }

  /// Puts the colours in place of the brushes, while the user draws. A colour
  /// that is taken, another tool and [back] close them; the picture does not.
  bool openColours() {
    if (!_mayCommand || value.mode != EditMode.draw) return false;
    _isColoursOpen.value = true;
    return true;
  }

  /// Puts the colours away. Returns whether they were there.
  bool closeColours() {
    final wasOpen = _isColoursOpen.value;
    _isColoursOpen.value = false;
    return wasOpen;
  }

  /// Finishes the edit, from outside of the tools or from [home]. What comes
  /// of it is in [ended]; a failure is a [notice] and the edit goes on.
  bool done() {
    if (!_mayCommand || _isInTool) return false;
    if (session.video?.value.refusal case final refusal?
        when refusal is! VideoEditRefusal$Busy) {
      tell(EditNotice$VideoRefused(refusal));
      return false;
    }
    return session.done();
  }

  /// Closes the edit without a result, from outside of the tools or from
  /// [home]. Asks first where the policy says so and something was changed;
  /// true then means it asks.
  bool close() {
    if (!_isFree || _isInTool) return false;
    switch (session.value) {
      case EditSessionState$Failed():
        _end(null);
        return true;
      case EditSessionState$Editing(hasChanges: true) when policy.asksOnClose:
        unawaited(_ask(EditDiscardReason.edit, session.discard));
        return true;
      case EditSessionState$Loading() || EditSessionState$Editing():
        return session.discard();
      case EditSessionState$Finishing() || EditSessionState$Closed():
        return false;
    }
  }

  /// Opens the host's panel for the text under edit
  /// ([EditSlots.textPanel]), or gives its place back to the keyboard. False
  /// when there is no panel or no text is typed.
  ///
  /// [anchor] is the button that was pressed, on the screen.
  bool toggleTextPanel({Rect? anchor}) {
    final panel = slots.textPanel;
    if (panel == null || !_mayCommand || !_isTypingText) return false;
    if (_handOver()) {
      session.entities.showKeyboard();
    } else {
      panel.open(session.entities, anchor: anchor);
    }
    return true;
  }

  /// Closes the host's panel for a text, with nothing in its place. Returns
  /// whether it was open.
  bool closeTextPanel() {
    final panel = slots.textPanel;
    if (panel == null || !panel.isOpen.value) return false;
    panel.close(toKeyboard: false);
    return true;
  }

  /// Is done with the text that is typed, as [EditPolicy.typing] says for
  /// [event]. False when none is, so a burst of taps is one.
  bool endTyping(EditTypingEvent event) {
    if (!_mayCommand || !_isTypingText) return false;
    final entities = session.entities;
    switch (policy.typing.of(event)) {
      case EditTypingAnswer.keeps:
        entities.select(null);
      case EditTypingAnswer.drops:
        entities.cancelEdit();
      case EditTypingAnswer.removes:
        entities.remove();
    }
    return true;
  }

  /// One level back, for the system's back and Escape: closes a popup, puts
  /// the eyedropper away, takes finishing back, closes the panel of a text,
  /// puts the colours away, takes back the choice of a shape to draw, ends what is selected or typed, ends the picking of an
  /// object, puts the cutout's brush away, closes a video's quality steps or
  /// the choice of its cover, leaves the tool, closes the edit; the first of
  /// them there is.
  bool back() {
    if (_isDisposed || isOver) return false;
    if (popups.value case final popup?) {
      return popup.isDismissible && popups.close();
    }
    if (_sampling != null) return _endSampling(null);
    if (session.value is EditSessionState$Finishing) {
      return session.cancelDone();
    }
    if (closeTextPanel() || closeColours()) return true;
    if (!_isInTool || !_mayGo) return close();
    if (!value.isResting) return cancel();
    if (value.mode == EditMode.draw) {
      if (session.paint.disarmShape() ||
          endTyping(EditTypingEvent.back) ||
          session.entities.back()) {
        return true;
      }
      if (session.paint.value.shape != null) {
        session.paint.releaseShape();
        return true;
      }
    }
    if (value.mode == EditMode.video && (session.video?.closeOpen() ?? false)) {
      return true;
    }
    if (value.mode == EditMode.cutout) {
      final cutout = session.cutout;
      if (cutout.cancelPick()) return true;
      if (cutout.value case CutoutState(brush: != null, isReady: true)) {
        cutout.setBrush(null);
        return true;
      }
    }
    return cancel();
  }

  Future<void> _ask(EditDiscardReason reason, VoidCallback proceed) async {
    _isAsking = true;
    // As under a popup of its own.
    closeTextPanel();
    EditorFocus.letGo();
    final bool proceeds;
    try {
      proceeds = await switch ((slots.confirmDiscard, place)) {
        (final ask?, final place?) when place.mounted => ask(place, reason),
        _ => popups.askDiscard(reason),
      };
    } finally {
      _isAsking = false;
    }
    if (proceeds && !_isDisposed) proceed();
  }

  /// Asks the host for content of [kind] and lays it over the picture, while
  /// the user draws. Completes with the new entity, or with null when nothing
  /// came of it. While one is asked for, another request is dropped.
  ///
  /// [context] is a place inside of the surface, [anchor] the button that was
  /// pressed, on the screen.
  Future<EntityId?> pickEntity(
    BuildContext context,
    EditContentKind kind, {
    Rect? anchor,
  }) async {
    final ask = slots.pickEntity;
    if (ask == null || !_mayCommand || value.mode != EditMode.draw) return null;
    closeTextPanel();
    return session.entities.pick(() {
      EditorFocus.letGo();
      return ask(
        EditContentRequest(
          context: context,
          kind: kind,
          anchor: anchor,
          addPhoto: session.addAsset,
        ),
      );
    });
  }

  /// Lets the user take a colour from the picture as it is seen. Completes
  /// with it, or with null when the user went back, when a colour is being
  /// taken already, and for a video, whose moving picture is not read.
  ///
  /// [pixelRatio] is the screen's.
  Future<EditColor?> takeColour({double pixelRatio = 1}) async {
    final (canvas, preview) = (_canvas, session.preview);
    final view = canvas?.view.value;
    if (!_mayCommand || preview is! EditPreview$Photo || view == null) {
      return null;
    }
    final sampling = _sampling = Completer<EditColor?>();
    final CanvasView(:size, :area) = view;
    try {
      final samples = await EditCanvas.samplesOf(
        controller: canvas!,
        preview: preview,
        padding: EdgeInsets.fromLTRB(
          area.left,
          area.top,
          size.width - area.right,
          size.height - area.bottom,
        ),
        pixelRatio: pixelRatio,
      );
      if (_sampling != sampling) return null;
      if (samples == null) {
        _endSampling(null);
      } else {
        _samples.value = samples;
      }
    } on Object {
      _endSampling(null);
      rethrow;
    }
    return sampling.future;
  }

  /// The user took [colour] with the eyedropper, or put it away (null).
  void endTaking(EditColor? colour) => _endSampling(colour);

  bool _endSampling(EditColor? colour) {
    final sampling = _sampling;
    if (sampling == null) return false;
    _sampling = null;
    if (!_isDisposed) _samples.value = null;
    sampling.complete(colour);
    return true;
  }

  // --- Notices ----------------------------------------------------------------

  /// Shows [notice] in place of the one that is up, for [noticeTime].
  void tell(EditNotice notice) {
    if (_isDisposed) return;
    _noticeEnd?.cancel();
    _notice.value = notice;
    _noticeEnd = Timer(noticeTime, dismissNotice);
  }

  /// Takes the notice away.
  void dismissNotice() {
    _noticeEnd?.cancel();
    if (!_isDisposed) _notice.value = null;
  }

  // --- The way between tools --------------------------------------------------

  // Two movements, whatever the ends are: first goes what is not there at the
  // end, then comes what was not there before.
  //
  // One that comes on the way goes on from there: what leaves comes back when
  // it is what is wanted again, and what arrives leaves.
  void _go(EditTool? next) {
    closeColours();
    final isLeaving = value.phase == EditSurfacePhase.leaving;
    _next = next;
    if (isLeaving && _modeOf(next) == value.mode) return _arrive();
    // The way of the picture stays the one it is on.
    if (isLeaving) return;
    _isBetweenTools = value.tool != null && next != null;
    // The picture is whole again when the frame it goes to takes over.
    _canvas
      ?..policy = EditCanvasPolicy(
        minZoom: _canvasPolicy.minZoom,
        maxZoom: _canvasPolicy.maxZoom,
        scrollStep: _canvasPolicy.scrollStep,
        overpull: _canvasPolicy.overpull,
        settle: _lengthOf(EditSurfacePhase.leaving),
        settleCurve: timing.leaving.curve,
      )
      ..resetZoom();
    _move(EditSurfacePhase.leaving);
  }

  static EditMode? _modeOf(EditTool? tool) =>
      tool == null ? null : EditMode.of(tool);

  bool _isHome(EditTool? tool) =>
      tool != null && home != null && EditMode.of(tool) == EditMode.of(home!);

  bool get _nextHasBars => _next == null || _isHome(_next);

  void _move(EditSurfacePhase phase) {
    _elapsed = Duration.zero;
    _barsFrom = _bars.value;
    _panelFrom = _panel.value;
    _pictureFrom = _picture.value;
    _state.value = EditSurfaceState(
      tool: value.tool,
      isHome: value.isHome,
      phase: phase,
    );
    _needsFrames.value = phase != EditSurfacePhase.resting;
    // What takes no time is there already.
    if (phase != EditSurfacePhase.resting) advance(Duration.zero);
  }

  EditSwitchLeg _legOf(EditSurfacePhase phase) => switch (phase) {
    EditSurfacePhase.resting => EditSwitchLeg.none,
    EditSurfacePhase.leaving => timing.leaving,
    EditSurfacePhase.arriving => timing.arriving,
  };

  bool _barsMoveIn(EditSurfacePhase phase) => switch (phase) {
    EditSurfacePhase.resting => false,
    EditSurfacePhase.leaving => _bars.value > 0 && !_nextHasBars,
    EditSurfacePhase.arriving => _bars.value < 1 && _nextHasBars,
  };

  // A part of the way takes a part of the time.
  static Duration _restOf(Duration length, double from, double to) =>
      length * (to - from).abs();

  Duration _lengthOf(EditSurfacePhase phase) {
    final EditSwitchLeg(:bars, :controls, :picture) = _legOf(phase);
    final to = phase == EditSurfacePhase.leaving ? 0.0 : 1.0;
    final isOnTheWay = !value.isResting;
    double from(double began, ValueNotifier<double> now) =>
        isOnTheWay ? began : now.value;
    var length = _barsMoveIn(phase)
        ? _restOf(bars, from(_barsFrom, _bars), to)
        : Duration.zero;
    if (value.tool == null) return length;
    for (final part in [
      _restOf(controls, from(_panelFrom, _panel), to),
      _restOf(picture, from(_pictureFrom, _picture), to),
    ]) {
      if (part > length) length = part;
    }
    return length;
  }

  /// Lets [elapsed] pass since the last call.
  void advance(Duration elapsed) {
    if (_isDisposed || value.isResting) return;
    _elapsed += elapsed;
    final isLeaving = value.phase == EditSurfacePhase.leaving;
    final leg = _legOf(value.phase);
    final to = isLeaving ? 0.0 : 1.0;
    final isThere = _elapsed >= _lengthOf(value.phase);
    double share(Duration whole, double from) {
      final length = _restOf(whole, from, to);
      if (_elapsed >= length) return to;
      return from +
          (to - from) *
              leg.curve.transform(
                _elapsed.inMicroseconds / length.inMicroseconds,
              );
    }

    if (_barsMoveIn(value.phase)) _bars.value = share(leg.bars, _barsFrom);
    if (value.tool != null) {
      _panel.value = share(leg.controls, _panelFrom);
      _picture.value = share(leg.picture, _pictureFrom);
    }
    if (!isThere) return;
    if (!isLeaving) {
      _canvas?.policy = _canvasPolicy;
      return _move(EditSurfacePhase.resting);
    }
    _arrive();
  }

  void _arrive() {
    _canvas?.tool = null;
    _state.value = EditSurfaceState(
      tool: _next,
      isHome: _isHome(_next),
      phase: EditSurfacePhase.arriving,
    );
    _syncTool();
    _move(EditSurfacePhase.arriving);
  }
}
