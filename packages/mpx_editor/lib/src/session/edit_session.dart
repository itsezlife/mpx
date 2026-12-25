import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/adjust/adjust.dart';
import 'package:mpx_editor/src/canvas/canvas.dart';
import 'package:mpx_editor/src/crop/crop.dart';
import 'package:mpx_editor/src/cutout/cutout.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/paint/paint.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/render/cutout_mask.dart';
import 'package:mpx_editor/src/render/motion/moving_scene.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/session/edit_brief.dart';
import 'package:mpx_editor/src/session/edit_files.dart';
import 'package:mpx_editor/src/session/edit_history.dart';
import 'package:mpx_editor/src/session/edit_item.dart';
import 'package:mpx_editor/src/session/edit_mode.dart';
import 'package:mpx_editor/src/session/edit_result.dart';
import 'package:mpx_editor/src/session/edit_session_policy.dart';
import 'package:mpx_editor/src/session/edit_session_state.dart';
import 'package:mpx_editor/src/video/video.dart';

/// One item's editing, without a widget: the recipe as it changes, one history
/// over all tools, the tool the user is in, Done and discard.
///
/// ```dart
/// final session = EditSession(
///   item: EditItem.photo(EditSource.file(path)),
///   brief: const EditBrief(tools: {EditTool.frame, EditTool.adjust}),
///   files: EditFiles.directory(directory),
///   encoder: encoder,
///   saved: draft?.edit,
/// );
/// await session.loaded;
/// session
///   ..enter(EditTool.adjust)
///   ..adjust.setValue(AdjustTool.contrast, 0.3)
///   ..acceptTool()
///   ..done();
/// final result = await session.result;
/// ```
///
/// It makes the tools' engines and gives each its own part of the recipe; the
/// controls work on them directly ([crop], [adjust], [paint], [entities],
/// [video]). Every step one of them finishes goes into the history.
///
/// **A tool** is entered with [enter], which sets a mark, and left with
/// [acceptTool] or [cancelTool], which goes back to the mark.
///
/// **Nothing is written before [done].** Then the files of the recipe and the
/// rendered photo go into [files], and [result] says what belongs to it. One
/// that is taken back or fails leaves no file.
///
/// The [value] says which commands make sense now. Each command says whether
/// it was taken; one at the wrong time is dropped, never queued.
///
/// The engines and the [preview] live until [dispose], so what shows them may
/// stay on screen after the session has closed. Dispose the canvas first.
final class EditSession implements ValueListenable<EditSessionState> {
  /// Opens [item] and starts to load it.
  ///
  /// [saved] is `EditResult.encoded` of an earlier session on the same item,
  /// and [settings] are its settings. One that does not read, or that names a
  /// file that is gone, opens as no edit at all; [restored] says why.
  /// [policy] is the platform's when null.
  ///
  /// [entityPicture] gives the pictures of the host's own content. [memory]
  /// is where the tools keep their last choices, [textLook] how the next text
  /// looks instead of as those say. [suggestedAngle] levels the picture, when
  /// something knows it.
  EditSession({
    required this.item,
    required this.brief,
    required this.files,
    required this.encoder,
    this.animationEncoder,
    Uint8List? saved,
    ExportSettings settings = const ExportSettings(),
    EditSessionPolicy? policy,
    this.entityPicture,
    EditorMemory? memory,
    EntityTextLook? textLook,
    EditAngle? suggestedAngle,
  }) : policy = policy ?? EditSessionPolicy.forPlatform(),
       _openedSettings = settings,
       _settings = ValueNotifier(settings) {
    unawaited(
      _load(
        saved,
        memory: memory,
        textLook: textLook,
        suggestedAngle: suggestedAngle,
      ),
    );
  }

  /// What is edited.
  final EditItem item;

  /// What is to be made of it.
  final EditBrief brief;

  /// Where the results go.
  final EditFiles files;

  /// Writes the rendered photo.
  final PixelEncoder encoder;

  /// Writes the photo that goes as an animation (`EditBrief.photoAnimates`);
  /// without one, or with one that is not available, it goes as a still.
  final AnimationEncoder? animationEncoder;

  /// How it behaves.
  final EditSessionPolicy policy;

  /// The pictures of the host's own content.
  final EntityPicture? entityPicture;

  final ValueNotifier<EditSessionState> _state = ValueNotifier(
    const EditSessionState$Loading(),
  );
  final ValueNotifier<EditRecipe?> _recipe = ValueNotifier(null);
  // With what a tool chose for the user, which is no change of theirs.
  ExportSettings _openedSettings;
  final ValueNotifier<ExportSettings> _settings;
  final Completer<EditSessionState> _loaded = Completer();
  final Completer<EditResult?> _result = Completer();
  bool _isDisposed = false;

  RestoredRecipe? _restored;
  EditPreview? _preview;
  _Engines? _engines;

  late final EditHistory _history;
  // What [EditSessionState$Editing.hasChanges] is held against.
  late final EditRecipe _opened;
  EditTool? _tool;
  Object? _failure;
  // While the engines are given a recipe they tell of each part on its own.
  bool _isApplying = false;
  // The finishing that counts; one that was taken back has another token.
  CancellationToken? _finishing;
  // What the last Done writes. One taken back before may end later, and must
  // leave alone what both write under one name: the user's own pictures.
  Set<RecipeAssetId> _writing = const {};
  Future<void> _dropped = Future.value();

  // --- What it is -------------------------------------------------------------

  @override
  EditSessionState get value => _state.value;

  /// The edit as it is now, a gesture in progress included; null while
  /// loading.
  ValueListenable<EditRecipe?> get recipe => _recipe;

  /// What the user chose about the file, but for a video's step, which the
  /// [video] tools hold until the result has both.
  ValueListenable<ExportSettings> get settings => _settings;

  /// Completes when loading ends, with the state it ended in.
  Future<EditSessionState> get loaded => _loaded.future;

  /// Completes when the session is over: with what came of it, or with null
  /// when it was discarded or disposed, changed nothing, or could not open.
  /// An attempt to finish that fails or is taken back does not complete it.
  Future<EditResult?> get result => _result.future;

  /// What came of reading the saved edit, once loaded; null without one.
  /// Anything but [RestoredRecipe$Ready] is worth a word to the user.
  RestoredRecipe? get restored => _restored;

  /// The picture with the edit, for the canvas; null while loading. A video's
  /// lies over the picture of its surface (`EditPreview$Video`).
  EditPreview? get preview => _preview;

  /// The crop. Throws a [StateError] before the session is [loaded], as the
  /// other tools do.
  CropController get crop => _loadedEngines.crop;

  /// The colour tools.
  AdjustController get adjust => _loadedEngines.adjust;

  /// The brushes and the shapes.
  PaintController get paint => _loadedEngines.paint;

  /// The texts, the host's stickers and the photos.
  EntitiesController get entities => _loadedEngines.entities;

  /// The cut-out of an object. Give it a segmenter with
  /// `CutoutController.look` for the picture's subjects to be found; without
  /// one the mask is worked by hand.
  CutoutController get cutout => _loadedEngines.cutout;

  /// The video tools; null for a photo.
  VideoEditController? get video => _loadedEngines.video;

  _Engines get _loadedEngines =>
      _engines ?? (throw StateError('The session is not loaded.'));

  /// What the canvas is worked with in the tool the user is in; null outside
  /// of the tools and for one that has only controls.
  CanvasTool? get canvasTool => switch (_tool) {
    null => null,
    EditTool.brush || EditTool.shapes => paint,
    EditTool.text || EditTool.stickers => entities,
    EditTool.cutout => cutout,
    final tool => EditMode.of(tool) == EditMode.crop ? crop : null,
  };

  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _state.removeListener(listener);

  /// Releases the session, its tools and its [preview]. An edit that is not
  /// finished is lost; one that is being finished leaves no file.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _finishing?.cancel();
    _complete(null);
    _engines?.dispose();
    _preview?.dispose();
    _state.dispose();
    _recipe.dispose();
    _settings.dispose();
  }

  // --- Loading ----------------------------------------------------------------

  bool get _isLoading => !_isDisposed && value is EditSessionState$Loading;

  Future<void> _load(
    Uint8List? saved, {
    required EditorMemory? memory,
    required EntityTextLook? textLook,
    required EditAngle? suggestedAngle,
  }) async {
    try {
      if (saved != null) {
        final names = await files.list();
        _restored = RestoredRecipe.read(saved, hasAsset: names.contains);
      }
      final recipe = await _read(_restored?.recipeOrNull);
      if (recipe == null || !_isLoading) return;
      _start(
        recipe,
        memory: memory,
        textLook: textLook,
        suggestedAngle: suggestedAngle,
      );
    } on Object catch (error, stackTrace) {
      if (!_isLoading) return;
      EditOp.notOpened.report(error, stackTrace, what: 'session');
      _state.value = EditSessionState$Failed(error);
      _complete(null);
    }
  }

  // Reads the item, and gives the recipe to start from; null when the session
  // was over first.
  Future<EditRecipe?> _read(EditRecipe? saved) async {
    switch (item) {
      case EditItem$Photo(:final source):
        final preview = await EditPreview.load(
          source,
          maxSide: brief.workingSide,
          recipe: saved,
          content: _content,
          plays: _canMove || _animates,
          playsCutout: _animates,
        );
        if (!_isLoading) {
          preview.dispose();
          return null;
        }
        return _open(preview);
      case EditItem$Video(:final surface, :final source):
        // Any change of it would fail once it is sent.
        if (!source.isEncodable) throw VideoNotEncodable(source.codec);
        final state = surface.state;
        await _Wait.until(
          state,
          () => state.value is! VideoSurfaceState$Loading,
        );
        if (state.value case VideoSurfaceState$Failed(:final code)) {
          throw EditRenderFailed(
            EditRenderFailed.unreadableSource,
            detail: code,
          );
        }
        if (!_isLoading) return null;
        return _open(
          EditPreview.video(
            surface,
            recipe:
                saved ??
                EditRecipe(
                  source: RecipeSource(
                    source.dimensions,
                    duration: source.duration,
                  ),
                ),
            maxSide: brief.workingSide,
            content: _content,
            plays: _canMove,
            rest: (policy.videoHere ?? VideoEditPolicy.$Android).frameRest,
          ),
        );
    }
  }

  // Its first picture has the stickers and photos of the saved edit, and a
  // paused video its colours.
  Future<EditRecipe> _open(EditPreview preview) async {
    _preview = preview;
    await _Wait.until(preview, () => preview.isSettled);
    return preview.recipe;
  }

  void _start(
    EditRecipe recipe, {
    required EditorMemory? memory,
    required EntityTextLook? textLook,
    required EditAngle? suggestedAngle,
  }) {
    final engines = _engines = _Engines.of(
      recipe,
      item: item,
      brief: brief,
      policy: policy,
      settings: _openedSettings,
      memory: memory,
      textLook: textLook,
      suggestedAngle: suggestedAngle,
      picture: switch (_preview) {
        final EditPreview$Photo preview => _SessionCutoutPicture(
          preview,
          addAsset,
        ),
        EditPreview$Video() || null => null,
      },
    );
    _openCorners(engines.crop);
    // What the brief fixes (the frame, a video's length) is on the item from
    // the start, and so no change of the user's.
    _opened = recipe
        .withGeometry(
          brief.frame.isLocked ? engines.crop.value.geometry : recipe.geometry,
        )
        .withVideo(engines.video?.value.part);
    _history = EditHistory(
      _opened,
      depth: policy.historyDepth,
      crossesTools: policy.undoCrossesTools,
    );
    for (final engine in engines.all) {
      engine
        ..keep(_opened)
        ..listen(onChanged: _follow, onStep: _step);
    }
    _publish();
    _loaded.complete(value);
  }

  // What the recipe only names: a file of this session's first, then one of
  // an earlier result.
  RenderContent get _content => RenderContent(
    asset: (id) => switch (_assets[id]) {
      final bytes? => EditSource.bytes(bytes),
      null => files.sourceOf(id),
    },
    entityPicture: entityPicture,
    // The ones the texts are edited with, or their lines break elsewhere.
    typefaces:
        (policy.entities ?? EntitiesPolicy.forEnvironment(policy.environment))
            .typefaces,
  );

  MotionPolicy get _motion =>
      policy.motion ?? MotionPolicy.forEnvironment(policy.environment);

  // Whether what the host has moving can move in the result, a cutout aside.
  // What does not is not shown moving either. A photo that must keep its alpha
  // is a still, for no video has any; and loops need a place for their files.
  bool get _canMove =>
      _motion.isSupported &&
      (item is! EditItem$Photo || (brief.photoMoves && !brief.output.alpha)) &&
      files.pathOf(_newName(_loopExtension)) != null;

  // Whether what moves makes the photo an animation, a cutout or not: all of it
  // is drawn for each frame, so nothing has to be laid over a video.
  bool get _animates =>
      item is EditItem$Photo &&
      brief.photoAnimates &&
      (animationEncoder?.isAvailable ?? false) &&
      files.pathOf(_newName(_loopExtension)) != null;

  static const String _loopExtension = 'mpxf';

  // --- The engines and the recipe ---------------------------------------------

  bool get _isEditing => !_isDisposed && value is EditSessionState$Editing;

  // An engine changed: the recipe follows.
  void _follow() {
    if (!_isEditing || _isApplying) return;
    final isAsking = entities.value.isPicking;
    if (isAsking != _isAsking) {
      _isAsking = isAsking;
      video?.happened(
        isAsking
            ? VideoPlaybackEvent.contentOpened
            : VideoPlaybackEvent.contentClosed,
      );
    }
    _publish();
  }

  // Whether the host was asked for content, as the video was told.
  bool _isAsking = false;

  // An engine finished a gesture or a command.
  void _step(_Engine<Object> engine) {
    if (!_isEditing || _isApplying) return;
    _history.push(engine.onto(_history.current));
    engine.keep(_history.current);
    _failure = null;
    _publish();
  }

  // Gives the engines the history's recipe, to those that show another one;
  // to all, dropping what they are at, when [isForced].
  void _apply({bool isForced = false}) {
    _isApplying = true;
    for (final engine in _engines!.all) {
      engine.show(_history.current, isForced: isForced);
    }
    _isApplying = false;
  }

  void _publish() {
    final engines = _engines!;
    var recipe = _history.current;
    for (final engine in engines.all) {
      recipe = engine.onto(recipe);
    }
    _recipe.value = recipe;
    final preview = _preview?..recipe = engines.shown(recipe);
    if (preview is EditPreview$Photo) preview.ghost = engines.ghost;
    _isApplying = true;
    engines.tellVideo(recipe);
    _isApplying = false;
    _state.value = EditSessionState$Editing(
      tool: _tool,
      canUndo: _canGoBack && _history.canUndo,
      canRedo: _canGoBack && _history.canRedo,
      isBusy: _isBusy,
      hasChanges: recipe != _opened,
      hasToolChanges: _tool != null && recipe != _history.marked,
      failure: _failure,
    );
  }

  bool get _isMoving => _engines!.all.any((engine) => !engine.isReady());

  bool get _isBusy => _isMoving || entities.value.isPicking;

  // A text being typed has the undo of its field.
  bool get _canGoBack =>
      !_isMoving && entities.value.phase is! EntitiesPhase$Editing;

  // --- Tools ------------------------------------------------------------------

  /// Enters [tool], one of the brief's. Within the same [EditMode] only the
  /// tool changes; another mode accepts the one before and sets a new mark.
  ///
  /// Refused while something is busy, and for the quality, which is no tool
  /// to be in. A tool the user is in already is not entered again.
  bool enter(EditTool tool) {
    final mode = EditMode.of(tool);
    if (!_isEditing || mode == null || !brief.tools.contains(tool)) {
      return false;
    }
    if (tool == _tool) return true;
    if (_isBusy) return false;
    _letGo();
    if (_tool == null || EditMode.of(_tool!) != mode) _history.mark();
    _setTool(tool);
    _failure = null;
    _publish();
    return true;
  }

  /// Leaves the tool and keeps what was done in it; its steps stay in the
  /// history. Refused while something is busy.
  bool acceptTool() {
    if (!_isEditing || _tool == null || _isBusy) return false;
    _letGo();
    _history.unmark();
    _setTool(null);
    _failure = null;
    _publish();
    return true;
  }

  /// Leaves the tool and makes everything as it was when it was entered, a
  /// gesture in progress included.
  ///
  /// Refused only while the host is asked for content, whose answer would
  /// come after it.
  bool cancelTool() {
    if (!_isEditing || _tool == null || entities.value.isPicking) return false;
    _history.returnToMark();
    _apply(isForced: true);
    _letGo();
    _setTool(null);
    _failure = null;
    _publish();
    return true;
  }

  // The video plays or stands by where the user is.
  void _setTool(EditTool? tool) {
    final (was, now) = (_isOverPicture(_tool), _isOverPicture(tool));
    _tool = tool;
    if (was == now) return;
    video?.happened(
      now ? VideoPlaybackEvent.toolEntered : VideoPlaybackEvent.toolLeft,
    );
  }

  // The timeline and what belongs to it lie beside the picture.
  static bool _isOverPicture(EditTool? tool) =>
      tool != null && EditMode.of(tool) != EditMode.video;

  // Nothing stays selected in a tool that is left; a text being typed is kept.
  void _letGo() {
    entities.select(null);
    paint.releaseShape();
    cutout.letGo();
  }

  // --- History ----------------------------------------------------------------

  /// Takes the last step back. Refused while something moves and while a text
  /// is typed; see [EditSessionPolicy.undoCrossesTools] for how far it goes.
  bool undo() => _go((history) => history.undo());

  /// Makes the last step that was undone again.
  bool redo() => _go((history) => history.redo());

  bool _go(bool Function(EditHistory history) move) {
    if (!_isEditing || !_canGoBack || !move(_history)) return false;
    _failure = null;
    _apply();
    _publish();
    return true;
  }

  // --- Beside the recipe ------------------------------------------------------

  // The files of this session's own, which are written when it finishes.
  final Map<RecipeAssetId, Uint8List> _assets = {};

  /// Sets whether the photo goes in high quality. A setting: no step, and the
  /// item is not edited by it.
  void setPhotoHd({required bool photoHd}) {
    if (_isEditing) {
      _settings.value = _settings.value.withPhotoHd(photoHd: photoHd);
    }
  }

  // Those of an earlier edit, or the first the user could choose.
  void _openCorners(CropController crop) {
    final radii = crop.cornerRadii;
    if (radii.isEmpty) return;
    final radius = _settings.value.cornerRadius ?? radii.first;
    _openedSettings = _settings.value = _settings.value.withCornerRadius(
      radius,
    );
    crop.setCornerRadius(radius);
  }

  /// Rounds the corners the picture is cut to by [radius], one of
  /// `CropController.cornerRadii`. A setting as [setPhotoHd] is; nothing where
  /// there is no choice.
  void setCornerRadius(double radius) {
    if (!_isEditing || !crop.cornerRadii.contains(radius)) return;
    _settings.value = _settings.value.withCornerRadius(radius);
    crop.setCornerRadius(radius);
  }

  /// Takes the [bytes] of an encoded picture the recipe will name, such as a
  /// photo to lay over the picture, and gives their name.
  ///
  /// They stay in memory. Finishing writes those the recipe still names; the
  /// rest leaves nothing behind.
  RecipeAssetId addAsset(Uint8List bytes, {String extension = 'png'}) {
    final name = _newName(extension);
    _assets[name] = bytes;
    return name;
  }

  static final math.Random _random = math.Random.secure();

  // Two sessions of different days write into one directory.
  static RecipeAssetId _newName(String extension) {
    final id = [
      for (var i = 0; i < 16; i++)
        _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    return RecipeAssetId('edit-$id.$extension');
  }

  // --- The end ----------------------------------------------------------------

  /// Finishes: keeps a text being typed, makes the files and closes with a
  /// result, or without one when nothing changed and the brief does not ask
  /// for it.
  ///
  /// Refused while something is busy, and while the video would be too large
  /// (`VideoEditState.refusal` says so). A failure returns to editing, with
  /// the reason in the state.
  bool done() {
    if (!_isEditing || _isBusy || video?.value.refusal != null) return false;
    entities.commitEdit();
    _failure = null;
    if (_history.current == _opened && !_hasOtherSettings) {
      if (!brief.alwaysResult) return _close(null);
    }
    unawaited(_finish(_finishing = CancellationToken()));
    return true;
  }

  /// Takes [done] back: the session edits again, where it was, and the files
  /// of the attempt go.
  bool cancelDone() {
    final finishing = _finishing;
    if (_isDisposed || finishing == null) return false;
    _finishing = null;
    finishing.cancel();
    _editAgain();
    return true;
  }

  /// Closes without a result. Whether to ask the user first is the shell's
  /// (`EditSessionState$Editing.hasChanges`). Refused while finishing: take
  /// that back first.
  bool discard() => (_isEditing || _isLoading) && _close(null);

  bool _close(EditResult? result) {
    _finishing = null;
    _state.value = EditSessionState$Closed(result);
    _complete(result);
    return true;
  }

  void _complete(EditResult? result) {
    if (!_loaded.isCompleted) _loaded.complete(value);
    if (!_result.isCompleted) _result.complete(result);
  }

  void _editAgain() {
    // The engines went on without the session.
    _apply();
    _publish();
  }

  /// Makes the files of the edit as it is now, as [done] does, while the user
  /// goes on: for a page whose controls change the item without a Done.
  /// Steps that are finished count, a gesture in progress does not, and a
  /// video too large to send is no reason to refuse.
  ///
  /// The files of every result belong to the host, which may delete those of
  /// an earlier one only once the session is over: undo brings back an edit
  /// that names them. One [cancellation] stops, or that fails, leaves no file.
  ///
  /// Throws a [StateError] while the session is not editing.
  Future<EditResult> save({CancellationToken? cancellation}) async {
    if (!_isEditing) throw StateError('There is no edit to save.');
    final written = <RecipeAssetId>{};
    final loops = <LoopKey, WrittenLoop>{};
    try {
      final result = await _make(
        written,
        cancellation: cancellation ?? CancellationToken(),
        onProgress: (_) {},
        loops: loops,
      );
      if (cancellation?.isCancelled ?? false) {
        throw const EditRenderFailed(EditRenderFailed.cancelled);
      }
      _saved.addAll(written.intersection(result.recipe.assets));
      if (result.motion?.assets case final assets?) {
        _loops.addAll({
          for (final MapEntry(:key, :value) in loops.entries)
            if (assets.contains(value.file)) key: value,
        });
      }
      return result;
    } on Object {
      await _drop(written);
      rethrow;
    }
  }

  // The files of the recipe that a result of [save] owns already.
  final Set<RecipeAssetId> _saved = {};

  // The loops those results own: the next one takes what would be the same.
  final Map<LoopKey, WrittenLoop> _loops = {};

  bool get _hasOtherSettings =>
      _settings.value.photoHd != _openedSettings.photoHd ||
      _settings.value.cornerRadius != _openedSettings.cornerRadius ||
      (video != null && video!.chosenStep != _openedSettings.videoStep);

  Future<void> _finish(CancellationToken token) async {
    bool isCurrent() => !_isDisposed && identical(_finishing, token);
    _state.value = const EditSessionState$Finishing();
    final written = _writing = {};
    try {
      final result = await _make(
        written,
        cancellation: token,
        onProgress: (progress) {
          if (isCurrent()) {
            _state.value = EditSessionState$Finishing(progress);
          }
        },
      );
      if (isCurrent()) {
        _close(result);
      } else {
        await _dropFinish(written);
      }
    } on Object catch (error, stackTrace) {
      await _dropFinish(written);
      if (!isCurrent()) return;
      EditOp.notFinished.report(error, stackTrace, what: 'session');
      _finishing = null;
      _failure = error;
      _editAgain();
    }
  }

  Future<void> _dropFinish(Set<RecipeAssetId> written) =>
      _dropped = _drop(switch (_writing) {
        final own when identical(own, written) => written,
        final next => written.difference(next),
      });

  // Makes the files of the result. Each name goes into [written] before the
  // file is begun, so a half-written one is known too. The loops it has go
  // into [loops].
  Future<EditResult> _make(
    Set<RecipeAssetId> written, {
    required CancellationToken cancellation,
    required ValueChanged<double> onProgress,
    Map<LoopKey, WrittenLoop>? loops,
  }) => _ResultMaking(
    this,
    recipe: _history.current,
    settings: video?.settingsOver(_settings.value) ?? _settings.value,
    written: written,
    cancellation: cancellation,
    onProgress: onProgress,
  ).run(loops ?? {});

  // The host's sweep finds what cannot be deleted now, so that is no reason to
  // fail.
  Future<void> _drop(Set<RecipeAssetId> written) async {
    if (written.isEmpty) return;
    try {
      await files.delete(written);
    } on Object catch (error, stackTrace) {
      EditOp.fileNotDeleted.report(error, stackTrace);
    }
  }
}

/// One making of a result's files, from the recipe as it was at its start: the
/// user may go on meanwhile.
final class _ResultMaking {
  _ResultMaking(
    this._session, {
    required this.recipe,
    required this.settings,
    required this.written,
    required this.cancellation,
    required this.onProgress,
  }) : _output = _session.video?.value.output,
       _cover = switch (_session.item) {
         EditItem$Video(:final surface) when !recipe.isEmpty => _coverOf(
           recipe,
           surface,
           _session,
         ),
         _ => null,
       };

  final EditSession _session;
  final EditRecipe recipe;
  final ExportSettings settings;
  final Set<RecipeAssetId> written;
  final CancellationToken cancellation;
  final ValueChanged<double> onProgress;

  // Null for a photo.
  final VideoOutput? _output;
  final Future<_Cover?> Function(CancellationToken cancellation)? _cover;

  EditBrief get _brief => _session.brief;
  EditFiles get _files => _session.files;
  PixelEncoder get _encoder => _session.encoder;
  RenderContent get _content => _session._content;
  MotionPolicy get _policy => _session._motion;

  Future<EditResult> run(Map<LoopKey, WrittenLoop> loops) async {
    final encoded = Uint8List.fromList(
      const EditRecipeBytesCodec().encode(recipe),
    );
    await _files.prepare();
    final scene = await _openScene();
    final animates = _session._animates;
    final canMove = !animates && _session._canMove && recipe.cutout == null;
    try {
      final moving = canMove ? scene : null;
      // The loops take most of the time where there are any.
      final share = switch (scene) {
        null => 1.0,
        _ when animates => 0.1,
        _ => canMove ? 0.25 : 1.0,
      };
      void onStill(double progress) => onProgress(progress * share);

      final (still, overlay) = switch (_session.item) {
        EditItem$Photo(:final source) => (
          await _still(source, recipe, onStill),
          null,
        ),
        EditItem$Video() => await _videoStills(
          moving == null ? recipe : _below(moving),
          moving?.stills ?? _content,
          onStill,
        ),
      };
      final motion = moving == null
          ? null
          : await _motion(
              moving,
              loops,
              (progress) => onProgress(share + (1 - share) * progress),
            );
      final animated = scene != null && animates
          ? await _animation(
              scene.periods,
              (progress) => onProgress(share + (1 - share) * progress),
            )
          : null;
      await _writeAssets();
      return EditResult(
        recipe: recipe,
        encoded: encoded,
        settings: settings,
        stillFile: still?.$1,
        still: still?.$2,
        overlay: overlay,
        motion: motion,
        animationFile: animated?.$1,
        animation: animated?.$2,
        uploadMargin: (_session.policy.videoHere ?? VideoEditPolicy.$Android)
            .uploadMargin,
        motionLoss: switch (scene) {
          null => null,
          _ when animated != null => null,
          _ when !canMove => MotionLoss.still,
          MovingScene(:final layers) when !layers.keepsOrder =>
            MotionLoss.order,
          _ => null,
        },
      );
    } finally {
      scene?.dispose();
    }
  }

  // --- Images ---

  Future<(RecipeAssetId, RenderedStill)> _render(
    StillFormat format,
    Future<RenderedStill> Function(String? path) draw,
  ) async {
    final name = EditSession._newName(switch (_encoder.formatFor(format)) {
      StillFormat.jpeg => 'jpg',
      StillFormat.png => 'png',
      StillFormat.webp => 'webp',
    });
    written.add(name);
    final still = await draw(_files.pathOf(name));
    if (still.bytes case final bytes? when !cancellation.isCancelled) {
      await _files.write(name, bytes);
    }
    return (name, still);
  }

  Future<(RecipeAssetId, RenderedStill)> _still(
    EditSource source,
    EditRecipe recipe,
    ValueChanged<double> onProgress,
  ) {
    final output = _brief.outputFor(settings);
    return _render(
      output.format,
      (path) => EditRender.still(
        source: source,
        recipe: recipe,
        encoder: _encoder,
        output: output,
        outputPath: path,
        maxBytes: _brief.maxBytes,
        content: _content,
        onProgress: onProgress,
        cancellation: cancellation,
      ),
    );
  }

  Future<RecipeAssetId> _over(
    EditRecipe recipe,
    RenderContent content, [
    ValueChanged<double>? onProgress,
  ]) async {
    final (name, _) = await _render(
      StillFormat.png,
      (path) => EditRender.overlay(
        recipe: recipe,
        encoder: _encoder,
        maxSide: _brief.workingSide,
        outputPath: path,
        content: content,
        onProgress: onProgress,
        cancellation: cancellation,
      ),
    );
    return name;
  }

  // What stands for the video, and what is drawn over it: [drawn] with
  // [content], which is the recipe less what goes another way.
  Future<((RecipeAssetId, RenderedStill)?, RecipeAssetId?)> _videoStills(
    EditRecipe drawn,
    RenderContent content,
    ValueChanged<double> onProgress,
  ) async {
    final overlay = drawn.paint == null && drawn.entities == null
        ? null
        : await _over(drawn, content, (progress) => onProgress(progress / 2));
    final cover = await _cover?.call(cancellation);
    if (cover == null) return (null, overlay);
    try {
      return (
        await _still(
          cover.source,
          cover.recipe,
          (progress) => onProgress((1 + progress) / 2),
        ),
        overlay,
      );
    } finally {
      cover.dispose();
    }
  }

  Future<void> _writeAssets() async {
    for (final name in recipe.assets) {
      final bytes = _session._saved.contains(name)
          ? null
          : _session._assets[name];
      if (bytes == null || cancellation.isCancelled) continue;
      written.add(name);
      await _session._dropped;
      await _files.write(name, bytes);
    }
  }

  // --- What moves ---

  // An export holds the picture for seconds: it is kept close to what it was.
  static const OutputSpec _pictureSpec = OutputSpec(quality: 95);

  // Null when nothing moves. Nothing is asked of the host when nothing says
  // that it does.
  Future<MovingScene?> _openScene() async {
    final entities = recipe.entities?.entities ?? const <EditEntity>[];
    final mayMove = entities.any(
      (entity) => switch (entity) {
        EditEntity$Host(:final animated) => animated,
        // Only the host knows which of its emoji do.
        EditEntity$Text(:final pictures) => pictures.isNotEmpty,
        EditEntity$Photo() => false,
      },
    );
    return mayMove
        ? await MovingScene.open(recipe, content: _content, policy: _policy)
        : null;
  }

  // What of the recipe lies under all that moves.
  EditRecipe _below(MovingScene scene) => recipe.withEntities(
    scene.layers.below.isEmpty ? null : EntitiesPart(scene.layers.below),
  );

  Future<EditMotion> _motion(
    MovingScene scene,
    Map<LoopKey, WrittenLoop> loops,
    ValueChanged<double> onProgress,
  ) async {
    final frame = EditFrame.of(recipe);
    final kept =
        _output?.compression.size ??
        frame.pixelsFor(OutputSpec(maxSide: _policy.photoSide));
    final scale = kept.width / frame.size.width;
    final length =
        _output?.duration ??
        _policy.photoLength(
          scene.periods,
          limit: _brief.videoLimits.maxDuration,
        );
    final above = scene.layers.above;
    final aboveFile = above.isEmpty
        ? null
        : await _over(
            EditRecipe(source: recipe.source, entities: EntitiesPart(above)),
            scene.stills,
          );
    final picture = switch (_session.item) {
      EditItem$Photo(:final source) => await _picture(
        source,
        _below(scene).withGeometry(null),
        scene.stills,
        scale: scale,
        length: length,
      ),
      EditItem$Video() => null,
    };
    final placed = await scene.write(
      scale: scale,
      length: length,
      pathFor: () {
        final name = EditSession._newName(EditSession._loopExtension);
        written.add(name);
        return (name, _files.pathOf(name)!);
      },
      known: _session._loops,
      onProgress: onProgress,
      cancellation: cancellation,
    );
    loops.addAll(placed.loops);
    return EditMotion(
      overlays: placed.overlays,
      above: aboveFile,
      picture: picture,
    );
  }

  // The whole photo, as large as leaves the crop the size of the output.
  Future<MotionPicture> _picture(
    EditSource source,
    EditRecipe recipe,
    RenderContent content, {
    required double scale,
    required Duration length,
  }) async {
    final MediaDimensions(:width, :height) = recipe.source.size;
    final (file, still) = await _render(
      _pictureSpec.format,
      (path) => EditRender.still(
        source: source,
        recipe: recipe,
        encoder: _encoder,
        output: _pictureSpec.copyWith(
          maxSide: math.min(
            _brief.workingSide,
            (math.max(width, height) * scale).ceil(),
          ),
        ),
        outputPath: path,
        content: content,
        cancellation: cancellation,
      ),
    );
    return MotionPicture(
      file: file,
      size: still.size,
      duration: length,
      frameRate: _policy.photoFrameRate,
    );
  }

  // --- The animation ---

  // The photo with all that is on it, drawn for each frame and encoded. Null
  // when the encoder could not: the still is there, and the user is told.
  Future<(RecipeAssetId, EncodedAnimation)?> _animation(
    Iterable<Duration> periods,
    ValueChanged<double> onProgress,
  ) async {
    final EditItem$Photo(:source) = _session.item as EditItem$Photo;
    final VideoEditLimits(:minDuration, :maxDuration) = _brief.videoLimits;
    final spec = AnimationSpec(
      duration: _policy
          .copyWith(
            photoShortest: minDuration > Duration.zero ? minDuration : null,
            photoLongest: maxDuration,
          )
          .photoLength(periods),
      frameRate: _policy.photoFrameRate,
      maxBytes: _brief.maxBytes,
    );
    final frames = EditSession._newName(EditSession._loopExtension);
    final name = EditSession._newName(AnimationFormat.webm.extension);
    written
      ..add(frames)
      ..add(name);
    final path = _files.pathOf(name)!;
    try {
      await EditRender.loop(
        source: source,
        recipe: recipe,
        output: _brief.outputFor(settings),
        duration: spec.duration,
        frameRate: spec.frameRate,
        outputPath: _files.pathOf(frames)!,
        content: _content,
        onProgress: (progress) => onProgress(progress * _drawnShare),
        cancellation: cancellation,
      );
      final encoded = await _session.animationEncoder!.encodeAnimation(
        _files.pathOf(frames)!,
        spec: spec,
        outputPath: path,
        onProgress: (progress) =>
            onProgress(_drawnShare + (1 - _drawnShare) * progress),
        cancellation: cancellation,
      );
      return (name, encoded);
    } on AnimationEncodeFailed catch (error, stackTrace) {
      if (cancellation.isCancelled) rethrow;
      // Too much for the limit is an answer; anything else is worth a look.
      if (error.code != AnimationEncodeFailed.tooLarge) {
        EditOp.animationNotEncoded.report(error, stackTrace);
      }
      return null;
    } finally {
      // One that cannot be deleted stays in [written], for a drop, and else is
      // the sweep's.
      await _session._drop({frames});
    }
  }

  // Of the time the animation takes.
  static const double _drawnShare = 0.4;

  // --- The cover ---

  // Reads what stands for the edited video where it does not play: its cover,
  // or the frame it begins with. A video goes without that rather than not at
  // all, so null when there is no such picture.
  static Future<_Cover?> Function(CancellationToken cancellation) _coverOf(
    EditRecipe recipe,
    VideoSurface surface,
    EditSession session,
  ) {
    final video = session.video;
    final workingSide = session.brief.workingSide;
    final part = recipe.video;
    if (part?.cover case VideoCover$Image(:final asset)) {
      final source = session._content.asset!(asset);
      final geometryOf = video!.coverGeometryOf;
      // The host chose the picture as it is: only its shape is the video's.
      final size = video.value.output.compression.size;
      return (_) async {
        final loaded = await source.load((size) => size);
        final whole = loaded.size;
        return _Cover(
          EditSource.image(loaded.image, size: whole),
          EditRecipe(
            source: RecipeSource(whole),
          ).withGeometry(geometryOf(whole, of: size)),
          loaded.image.dispose,
        );
      };
    }
    final time = switch (part?.cover) {
      VideoCover$Frame(:final time) => time,
      _ => part?.avatarStart ?? part?.trim?.start ?? Duration.zero,
    };
    return (cancellation) async {
      try {
        final frame = await surface.frames.frameAt(
          time,
          maxSide: workingSide,
          cancellation: cancellation,
        );
        if (frame == null) return null;
        return _Cover(
          EditSource.image(frame.image, size: recipe.source.size),
          recipe,
          frame.dispose,
        );
      } on VideoFrameFailed {
        return null;
      }
    };
  }
}

/// What a video's still is drawn from.
final class _Cover {
  const _Cover(this.source, this.recipe, this.dispose);

  final EditSource source;
  final EditRecipe recipe;
  final VoidCallback dispose;
}

/// The engines of one session, and what is the same for all of them.
final class _Engines {
  _Engines._({
    required this.crop,
    required this.adjust,
    required this.paint,
    required this.entities,
    required this.cutout,
    required this.video,
  });

  factory _Engines.of(
    EditRecipe recipe, {
    required EditItem item,
    required EditBrief brief,
    required EditSessionPolicy policy,
    required ExportSettings settings,
    required EditorMemory? memory,
    required EntityTextLook? textLook,
    required EditAngle? suggestedAngle,
    required CutoutPicture? picture,
  }) {
    final environment = policy.environment;
    final source = recipe.source.size;
    return _Engines._(
      crop: CropController(
        source: source,
        geometry: recipe.geometry,
        frame: brief.frame,
        kind: item.kind,
        policy: policy.crop,
        hasWheel: brief.tools.contains(EditTool.wheel),
        suggestedAngle: suggestedAngle,
        environment: environment,
      ),
      adjust: AdjustController(
        part: recipe.adjust,
        policy: policy.adjust ?? AdjustPolicy.forEnvironment(environment),
        support: _supportOf(item, brief.tools),
      ),
      paint: PaintController(
        source: source,
        paint: recipe.paint,
        policy: policy.paint,
        kind: item.kind,
        memory: memory,
        environment: environment,
      ),
      entities: EntitiesController(
        source: source,
        part: recipe.entities,
        policy: policy.entities,
        environment: environment,
        look: textLook,
        memory: memory,
      ),
      cutout: CutoutController(
        source: source,
        part: recipe.cutout,
        picture: picture,
        policy: policy.cutout,
        environment: environment,
      ),
      video: switch (item) {
        EditItem$Photo() => null,
        EditItem$Video(:final surface, :final source, :final sourceBytes) =>
          VideoEditController(
            surface: surface,
            source: source,
            sourceBytes: sourceBytes,
            policy:
                policy.videoHere ??
                (throw UnsupportedError('No video is edited here.')),
            limits: brief.videoLimits,
            memory: memory,
            part: recipe.video,
            settings: settings,
          ),
      },
    );
  }

  // What is drawn, less what the brief leaves out.
  static AdjustSupport _supportOf(EditItem item, Set<EditTool> tools) {
    final drawn = switch (item) {
      EditItem$Photo(:final kind) => AdjustReach.of(kind),
      EditItem$Video(:final surface) =>
        surface.effects?.support ?? AdjustSupport.none,
    };
    return AdjustSupport(
      tools: drawn.tools,
      tints: drawn.tints,
      blur: drawn.blur && tools.contains(EditTool.blur),
      curves: drawn.curves && tools.contains(EditTool.curves),
    );
  }

  final CropController crop;
  final AdjustController adjust;
  final PaintController paint;
  final EntitiesController entities;
  final CutoutController cutout;
  final VideoEditController? video;

  /// Every engine as the session sees it.
  late final List<_Engine<Object>> all = [
    _Engine<GeometryPart>(
      engine: crop,
      read: () => crop.value.geometry,
      isReady: () => crop.value.isReady,
      of: (recipe) => recipe.geometry,
      put: (recipe, part) => recipe.withGeometry(part),
      restore: crop.restore,
      onStep: (tell) => crop.addEventListener((event) {
        if (event is CropEvent$Step) tell();
      }),
    ),
    _Engine<AdjustPart>(
      engine: adjust,
      read: () => adjust.value.part,
      isReady: () => adjust.value.isReady,
      of: (recipe) => recipe.adjust,
      put: (recipe, part) => recipe.withAdjust(part),
      restore: adjust.restore,
      onStep: (tell) => adjust.addEventListener((event) {
        if (event is AdjustEvent$Step) tell();
      }),
    ),
    _Engine<PaintPart>(
      engine: paint,
      read: () => paint.value.paint,
      isReady: () => paint.value.isReady,
      of: (recipe) => recipe.paint,
      put: (recipe, part) => recipe.withPaint(part),
      restore: paint.restore,
      onStep: (tell) => paint.addEventListener((event) {
        if (event is PaintEvent$Step) tell();
      }),
    ),
    _Engine<EntitiesPart>(
      engine: entities,
      read: () => entities.value.part,
      isReady: () => entities.value.isReady,
      of: (recipe) => recipe.entities,
      put: (recipe, part) => recipe.withEntities(part),
      restore: entities.restore,
      onStep: (tell) => entities.addEventListener((event) {
        if (event is EntitiesEvent$Step) tell();
      }),
    ),
    _Engine<CutoutPart>(
      engine: cutout,
      read: () => cutout.value.part,
      isReady: () => cutout.value.isReady,
      of: (recipe) => recipe.cutout,
      put: (recipe, part) => recipe.withCutout(part),
      restore: cutout.restore,
      onStep: (tell) => cutout.addEventListener((event) {
        if (event is CutoutEvent$Step) tell();
      }),
    ),
    if (video case final video?)
      _Engine<VideoPart>(
        engine: video,
        read: () => video.value.part,
        isReady: () => video.value.refusal is! VideoEditRefusal$Busy,
        of: (recipe) => recipe.video,
        put: (recipe, part) => recipe.withVideo(part),
        restore: video.restore,
        onStep: (tell) => video.addEventListener((event) {
          if (event is VideoEditEvent$Step) tell();
        }),
      ),
  ];

  /// What the picture shows of [recipe]: not the colours while they are
  /// compared, not a text its field shows, and not the outline while the mask
  /// is worked: its strokes move the edge.
  EditRecipe shown(EditRecipe recipe) {
    var shown = recipe;
    if (adjust.value.phase is AdjustPhase$Comparing) {
      shown = shown.withAdjust(null);
    }
    if (entities.value case EntitiesState(
      phase: EntitiesPhase$Editing(),
      :final partUnderEdit,
    )) {
      shown = shown.withEntities(partUnderEdit);
    }
    if (cutout.value.brush != null) {
      shown = shown.withCutout(shown.cutout?.copyWith(outline: 0));
    }
    return shown;
  }

  /// How much of what is cut away is seen.
  double get ghost =>
      cutout.value.brush == MaskMode.restore ? cutout.policy.ghost : 0;

  (GeometryPart?, bool)? _told;

  /// Tells the video tools what the others make of its frames, for the size
  /// of the result.
  void tellVideo(EditRecipe recipe) {
    final picture = (
      recipe.geometry,
      recipe.adjust != null || recipe.paint != null || recipe.entities != null,
    );
    if (video == null || picture == _told) return;
    _told = picture;
    video!.setPicture(geometry: picture.$1, isDrawnOver: picture.$2);
  }

  void dispose() {
    crop.dispose();
    adjust.dispose();
    paint.dispose();
    entities.dispose();
    cutout.dispose();
    video?.dispose();
  }
}

/// The picture as the cutout works on it: the preview's, and masks that are
/// files of the session.
final class _SessionCutoutPicture implements CutoutPicture {
  const _SessionCutoutPicture(this._preview, this._addAsset);

  final EditPreview$Photo _preview;
  final RecipeAssetId Function(Uint8List bytes) _addAsset;

  @override
  Future<PixelImage> readStill() => _preview.readSource();

  @override
  Future<RecipeAssetId> addMask(
    MediaDimensions size,
    List<SegmentedInstance> subjects,
    CutoutEdge edge,
  ) async => _addAsset(
    await CutoutMask.encode(
      size,
      subjects,
      blur: edge.blur,
      contrast: edge.contrast,
    ),
  );

  @override
  Future<void> shown() => _Wait.until(_preview, () => _preview.isSettled);
}

/// One engine as the session sees it: a part of the recipe that changes, tells
/// of its steps, and can be put back.
final class _Engine<P extends Object> {
  _Engine({
    required this.engine,
    required P? Function() read,
    required this.isReady,
    required P? Function(EditRecipe recipe) of,
    required EditRecipe Function(EditRecipe recipe, P? part) put,
    required void Function(P? part) restore,
    required void Function(VoidCallback tell) onStep,
  }) : _read = read,
       _of = of,
       _put = put,
       _restore = restore,
       _onStep = onStep;

  final Listenable engine;
  final bool Function() isReady;
  final P? Function() _read;
  final P? Function(EditRecipe recipe) _of;
  final EditRecipe Function(EditRecipe recipe, P? part) _put;
  final void Function(P? part) _restore;
  final void Function(VoidCallback tell) _onStep;

  // The history's part it stands for, and how the engine itself reads that:
  // the two may differ by a rounding, which is no change of the user's.
  P? _kept;
  P? _asRead;

  void listen({
    required VoidCallback onChanged,
    required void Function(_Engine<Object> engine) onStep,
  }) {
    engine.addListener(onChanged);
    _onStep(() => onStep(this));
  }

  /// [recipe] is the history's now, and the engine has its part.
  void keep(EditRecipe recipe) {
    _kept = _of(recipe);
    _asRead = _read();
  }

  /// [recipe] with what the engine is at, a gesture in progress included.
  EditRecipe onto(EditRecipe recipe) =>
      _read() == _asRead ? recipe : _put(recipe, _read());

  /// Puts the engine at its part of [recipe], unless it is there.
  void show(EditRecipe recipe, {required bool isForced}) {
    if (!isForced && _read() == _asRead && _of(recipe) == _kept) return;
    _restore(_of(recipe));
    keep(recipe);
  }
}

/// Waits for something that tells when it changed.
abstract final class _Wait {
  static Future<void> until(Listenable listenable, bool Function() isSo) async {
    if (isSo()) return;
    final reached = Completer<void>();
    void look() {
      if (!reached.isCompleted && isSo()) reached.complete();
    }

    listenable.addListener(look);
    await reached.future;
    listenable.removeListener(look);
  }
}
