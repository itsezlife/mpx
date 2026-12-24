import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/library/edited_keys.dart';
import 'package:mpx_ui/src/library/picker_captures.dart';
import 'package:mpx_ui/src/library/picker_edit_state.dart';

/// The untouched original of an item, held while it is edited.
@immutable
final class PickerEditSource {
  /// Creates the source; [onRelease] runs when nothing reads it any more.
  const PickerEditSource(this.photo, {this.onRelease});

  /// The picture.
  final EditSource photo;

  /// Gives back what holds it, a file lease.
  final VoidCallback? onRelease;

  /// The original of [asset] in [library], as a file.
  static Future<PickerEditSource> ofLibrary(
    MediaLibrary library,
    LibraryAsset asset,
    CancellationToken cancellation,
  ) async {
    final lease = await library.original(asset.id, cancellation: cancellation);
    return PickerEditSource(
      EditSource.file(lease.path),
      onRelease: () => unawaited(lease.release()),
    );
  }
}

/// How an edited item is shown wherever the picker shows it.
@immutable
final class EditedPicture {
  /// Creates the picture.
  const EditedPicture({
    required this.key,
    required this.descriptor,
    required this.size,
  });

  /// The picture of [result]; null when the photo is as it was.
  static EditedPicture? of(EditResult result) {
    final file = result.stillFile;
    if (file == null || result.recipe.isEmpty) return null;
    final key = EditedKeys.keyOf(file);
    final size = EditFrame.of(result.recipe).size;
    return EditedPicture(
      key: key,
      size: size,
      descriptor: MediaDescriptor(
        key: key,
        kind: MediaKind.still,
        dimensions: MediaDimensions(
          size.width.round().clamp(1, 1 << 30),
          size.height.round().clamp(1, 1 << 30),
        ),
      ),
    );
  }

  /// Names the picture for the asset cache; [EditedFetcher] serves it.
  final MediaKey key;

  /// What the cache is told of it.
  final MediaDescriptor descriptor;

  /// Its size in the original's pixels: exact, so it lies where the editor
  /// had it.
  final Size size;
}

/// The page an edit is entered from: the picker's viewer.
///
/// `PickerViewerChrome` makes one over its `ViewerController`; a host with a
/// page of its own brings its own.
abstract interface class PickerEditPage {
  /// Holds the page on the item it shows: no paging, no dismiss, no zoom.
  /// What would leave the page calls [onBack] until [release]. False when the
  /// page cannot be held now.
  bool hold(VoidCallback onBack);

  /// Ends the hold.
  void release();

  /// Completes when the picture lies at its fitted place.
  Future<void> whenAtRest();

  /// Makes the page ready to show [picture] for the item [key] with no frame
  /// between, or the item's own picture for null. Completes when it is ready,
  /// or when it takes too long.
  Future<void> prepare(MediaKey key, EditedPicture? picture);
}

/// The editor of a picker: which tools an item has, the one edit that is
/// open, and what came of each item so far, in memory.
///
/// A picker given one offers the tools on its viewer's page and shows edited
/// items edited, in the grid, the strip and the selected preview. Without one
/// the picker has no editor.
///
/// ## An edit
///
/// Each visit to a tool is an edit of its own: [enter] opens the untouched
/// original with the item's last edit in it, and leaving the tool finishes it.
/// So the page shows real files outside of the tools, and nothing has to be
/// finished before the item is sent; wait for [settled] first.
///
/// | | idle | opening | open | busy |
/// | --- | --- | --- | --- | --- |
/// | [enter] | yes (1) | | | |
/// | [setPhotoHd] | yes | | | |
/// | [open] | yes | | | |
/// | [back] | | stops it | one level back | |
///
/// 1. Not while a caption is typed ([isTyping]), and only when the page can
///    be held.
///
/// Whatever is refused is dropped, never queued: a burst of taps opens one
/// tool.
///
/// ## Files
///
/// The files of [results] are the host's to store with its draft. The editor
/// deletes those of a result another one replaces, and of an item it [drop]s.
final class PickerEditor {
  /// Creates the editor.
  ///
  /// [sourceOf] gives the untouched original of an item
  /// ([PickerEditSource.ofLibrary] for a library's). [files] keeps what is
  /// made, and the picker's asset pipeline serves it through an
  /// [EditedFetcher]; [encoder] writes the pictures.
  ///
  /// [results] are those of an earlier draft, by the keys the selection holds.
  /// [onChanged] is told each new one, and null for an item whose edit was
  /// taken back.
  ///
  /// A [scenario] with a frame that is always there (an avatar) has no plain
  /// page to enter from: use [open] or `MediaEditor.open`.
  PickerEditor({
    required this.sourceOf,
    required this.files,
    required this.encoder,
    this.scenario = EditScenario.attach,
    this.skin = const EditorSkin(),
    this.policy,
    this.slots = const EditSlots(),
    this.entityPicture,
    this.memory,
    this.textLook = const EntityTextLook(),
    this.onChanged,
    Map<MediaKey, EditResult> results = const {},
  }) : assert(
         slots.top == null && slots.bottom == null,
         'The page has the bars, not the editor.',
       ),
       _results = ValueNotifier(Map.unmodifiable(results)) {
    for (final MapEntry(:key, :value) in results.entries) {
      _keepPicture(key, value);
    }
  }

  /// Gives the untouched original of an item.
  final Future<PickerEditSource> Function(
    LibraryAsset asset,
    CancellationToken cancellation,
  )
  sourceOf;

  /// Where the results go.
  final EditFiles files;

  /// Writes the pictures.
  final PixelEncoder encoder;

  /// What the edit is for.
  final EditScenario scenario;

  /// The look of the tools.
  final EditSkin skin;

  /// Changes the platform's behaviour, as `EditSurface.policy` does.
  final EditPolicy Function(EditPolicy preset)? policy;

  /// The host's content, its face detector and its own prompts; no bars.
  final EditSlots slots;

  /// The pictures of the host's own content.
  final EntityPicture? entityPicture;

  /// Where the tools keep their last choices.
  final EditorMemory? memory;

  /// How the next text looks.
  final EntityTextLook textLook;

  /// Told what came of an item; null when it is as it was again.
  final void Function(MediaKey key, EditResult? result)? onChanged;

  final ValueNotifier<PickerEditState> _state = ValueNotifier(
    const PickerEditState$Idle(),
  );
  final ValueNotifier<Map<MediaKey, EditResult>> _results;
  final Map<MediaKey, EditedPicture> _pictures = {};
  final ValueNotifier<EditNotice?> _notice = ValueNotifier(null);
  Timer? _noticeEnd;
  Completer<void>? _settled;
  _Visit? _visit;
  bool _isDisposed = false;

  /// Whether the user types a caption: no tool is entered meanwhile. The
  /// picker's viewer keeps it for a field in its bottom slot; a host whose
  /// field lies elsewhere sets it.
  bool isTyping = false;

  // --- What it is -------------------------------------------------------------

  /// What it is at.
  ValueListenable<PickerEditState> get state => _state;

  /// What came of each item, by the key the selection holds.
  ValueListenable<Map<MediaKey, EditResult>> get results => _results;

  /// The word to the user on the page: an item that could not be opened, a
  /// file that could not be made.
  ValueListenable<EditNotice?> get notice => _notice;

  /// Completes when nothing is under way: [results] then has the last edit. At
  /// once when idle.
  Future<void> get settled =>
      _state.value is PickerEditState$Idle || _isDisposed
      ? Future.value()
      : (_settled ??= Completer()).future;

  /// How the item [key] is shown; null when its photo is not edited.
  EditedPicture? pictureOf(MediaKey key) => _pictures[key];

  /// Whether the photo [key] goes in high quality.
  bool photoHdOf(MediaKey key) => switch (_state.value) {
    PickerEditState$Busy(key: final busy, :final photoHd?) when busy == key =>
      photoHd,
    _ => _results.value[key]?.settings.photoHd ?? false,
  };

  /// What [asset] is for the tools; null for what is not edited here (yet): a
  /// video, an animated picture.
  EditSourceKind? kindOf(LibraryAsset asset) =>
      asset.kind == LibraryAssetKind.photo &&
          !asset.has(LibraryAssetSubtype.animated)
      ? EditSourceKind.photo
      : null;

  /// The tools of [asset] under [policy]; empty when it goes as it is.
  Set<EditTool> toolsFor(LibraryAsset asset, EditPolicy policy) =>
      switch (kindOf(asset)) {
        final kind? => {
          for (final tool in policy.toolsFor(scenario, kind))
            // The surface offers it only where something finds the objects.
            if (tool != EditTool.cutout || slots.segmenter != null) tool,
        },
        null => const {},
      };

  /// Whether [asset] has a choice of quality under [policy].
  bool offersPhotoHd(LibraryAsset asset, EditPolicy policy) =>
      scenario.hdOutput != null &&
      toolsFor(asset, policy).contains(EditTool.quality);

  /// Stops what is under way without a result and releases the editor. No file
  /// is deleted.
  void dispose() {
    if (_isDisposed) return;
    if (_visit case final visit?) _end(visit);
    _isDisposed = true;
    _noticeEnd?.cancel();
    _state.dispose();
    _results.dispose();
    _notice.dispose();
  }

  // --- Commands ---------------------------------------------------------------

  bool get _isFree => !_isDisposed && _state.value is PickerEditState$Idle;

  /// Enters [tool] on [asset], shown by [page]; false when refused.
  bool enter(
    LibraryAsset asset,
    EditTool tool, {
    required PickerEditPage page,
    required EditPolicy policy,
    EditSwitchTiming? timing,
  }) {
    if (!_isFree ||
        isTyping ||
        scenario.frame.isLocked ||
        EditMode.of(tool) == null ||
        !toolsFor(asset, policy).contains(tool)) {
      return false;
    }
    final visit = _Visit(asset, policy, page);
    if (!page.hold(() => _back(visit))) return false;
    visit.isHolding = true;
    _begin(visit, PickerEditState$Opening(visit.key, tool));
    unawaited(_open(visit, tool, timing ?? skin.timing));
    return true;
  }

  /// One level back: stops a tool that is opening, else as
  /// `EditSurfaceController.back`. False when nothing took it.
  bool back() => switch (_visit) {
    final visit? => _back(visit),
    null => false,
  };

  bool _back(_Visit visit) {
    if (visit.isOver) return false;
    if (visit.surface case final surface?) return surface.back();
    if (_state.value is! PickerEditState$Opening) return false;
    _end(visit);
    return true;
  }

  /// Sets whether the photo [asset] goes in high quality, and makes its file
  /// so; false when refused. [page] is where it shows, if it does.
  bool setPhotoHd(
    LibraryAsset asset, {
    required bool photoHd,
    required EditPolicy policy,
    PickerEditPage? page,
  }) {
    final key = PickerCaptureKeys.keyOf(asset);
    if (!_isFree ||
        !offersPhotoHd(asset, policy) ||
        photoHd == photoHdOf(key)) {
      return false;
    }
    final last = _results.value[key];
    if (!photoHd && last != null && last.recipe.isEmpty) {
      // The original, as it goes without the editor.
      _store(key, null);
      return true;
    }
    final visit = _Visit(asset, policy, page);
    _begin(visit, PickerEditState$Busy(key, photoHd: photoHd));
    unawaited(_remake(visit, photoHd: photoHd));
    return true;
  }

  /// Edits [asset] in a route of its own over [context], for a place without a
  /// viewer's page: a box that confirms what is sent. Completes with the
  /// item's result, once the editor closed; with the last one when nothing
  /// changed or the editor is busy.
  Future<EditResult?> open(BuildContext context, LibraryAsset asset) async {
    final key = PickerCaptureKeys.keyOf(asset);
    final kind = kindOf(asset);
    if (!_isFree || kind == null) return _results.value[key];
    final visit = _Visit(
      asset,
      EditPolicyScope.resolve(context, policy: policy),
      null,
    );
    _begin(visit, PickerEditState$Busy(key));
    try {
      visit.source = await sourceOf(asset, visit.cancellation);
      if (!visit.isOver && context.mounted) {
        final last = _results.value[key];
        final result = await MediaEditor.open(
          context,
          item: EditItem.photo(visit.source!.photo, kind: kind),
          scenario: scenario,
          files: files,
          encoder: encoder,
          saved: last?.encoded,
          settings: last?.settings ?? const ExportSettings(),
          slots: slots,
          entityPicture: entityPicture,
          memory: memory,
          textLook: textLook,
          policy: policy,
          skin: skin,
        );
        if (result != null) _take(visit, result);
      }
    } on Object catch (error) {
      if (!visit.isOver) _tell(EditNotice$NotOpened(error));
    }
    _end(visit);
    return _isDisposed ? null : _results.value[key];
  }

  /// Lets the item [key] go, with the files of its edit: it was taken out of
  /// what is sent. An edit of it that is open ends without a result.
  void drop(MediaKey key) {
    if (_isDisposed) return;
    if (_visit case final visit? when visit.key == key) _end(visit);
    if (_results.value.containsKey(key)) _store(key, null);
  }

  /// The [page] goes: what is open on it ends without a result, if it was not
  /// finished yet.
  void leave(PickerEditPage page) {
    if (_visit case final visit? when identical(visit.page, page)) {
      // The quality is made without the page.
      if (_state.value is PickerEditState$Busy) {
        visit.page = null;
      } else {
        _end(visit);
      }
    }
  }

  // --- A visit ----------------------------------------------------------------

  void _begin(_Visit visit, PickerEditState state) {
    _dismissNotice();
    _visit = visit;
    _state.value = state;
  }

  void _end(_Visit visit) {
    // Something came after it was over.
    if (visit.isOver) return visit.dispose();
    visit
      ..isOver = true
      ..cancellation.cancel();
    if (visit.isHolding) visit.page?.release();
    if (identical(_visit, visit)) {
      _visit = null;
      if (!_isDisposed) _state.value = const PickerEditState$Idle();
      _settled?.complete();
      _settled = null;
    }
    // The surface's widget goes with the next frame, and before it.
    SchedulerBinding.instance
      ..addPostFrameCallback((_) => visit.dispose())
      ..scheduleFrame();
  }

  EditSession _sessionOf(_Visit visit) {
    final last = _results.value[visit.key];
    return EditSession(
      item: EditItem.photo(visit.source!.photo, kind: kindOf(visit.asset)!),
      brief: visit.policy.briefFor(scenario, kindOf(visit.asset)!),
      files: files,
      encoder: encoder,
      saved: last?.encoded,
      settings: last?.settings ?? const ExportSettings(),
      policy: visit.policy.session,
      entityPicture: entityPicture,
      memory: memory,
      textLook: textLook,
    );
  }

  // The session of [visit], loaded; null when the visit ended first.
  Future<EditSession?> _load(_Visit visit) async {
    visit.source = await sourceOf(visit.asset, visit.cancellation);
    if (visit.isOver) return null;
    final session = visit.session = _sessionOf(visit);
    await session.loaded;
    if (visit.isOver) return null;
    if (session.value case EditSessionState$Failed(:final error)) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
    return session;
  }

  Future<void> _open(
    _Visit visit,
    EditTool tool,
    EditSwitchTiming timing,
  ) async {
    final EditSession? session;
    try {
      session = await _load(visit);
      await visit.page?.whenAtRest();
    } on Object catch (error) {
      if (!visit.isOver) {
        _tell(EditNotice$NotOpened(error));
        _end(visit);
      }
      return visit.dispose();
    }
    if (session == null || visit.isOver) return visit.dispose();
    final surface = visit.surface = EditSurfaceController(
      session: session,
      slots: slots,
      policy: visit.policy,
      timing: timing,
      memory: memory,
    );
    unawaited(surface.ended.then((result) => _land(visit, result)));
    if (!surface.enter(tool)) return _end(visit);
    surface.addListener(() => _follow(visit));
    session.addListener(() => _follow(visit));
    _state.value = PickerEditState$Open(visit.key, surface);
  }

  void _follow(_Visit visit) {
    final surface = visit.surface!;
    if (visit.isOver || surface.isOver) return;
    switch (surface.session.value) {
      case EditSessionState$Finishing():
        visit.isFinishing = true;
      case EditSessionState$Editing() when visit.isFinishing:
        // It failed, or the user took it back: theirs to end from here.
        visit
          ..isFinishing = false
          ..endsItself = false;
        _state.value = PickerEditState$Open(
          visit.key,
          surface,
          endsItself: false,
        );
      case EditSessionState$Editing(tool: null) when visit.endsItself:
        // Not within the surface's own step.
        scheduleMicrotask(() => _leave(visit));
      case _:
        break;
    }
  }

  // The tool was left and the picture is back in its place: the edit is made.
  void _leave(_Visit visit) {
    final surface = visit.surface!;
    if (visit.isOver || surface.isOver || !visit.endsItself) return;
    final EditSurfaceController(:value, :session) = surface;
    if (!value.isResting || value.tool != null) return;
    if (session.value case EditSessionState$Editing(:final hasChanges)) {
      if (hasChanges) {
        surface.done();
      } else {
        session.discard();
      }
    }
  }

  // The surface stays until the page shows what it shows.
  Future<void> _land(_Visit visit, EditResult? result) async {
    if (visit.isOver) return;
    if (result != null) {
      await visit.page?.prepare(visit.key, EditedPicture.of(result));
      _take(visit, result);
      if (visit.isOver) return;
      // A frame of the page with the new picture in it.
      await SchedulerBinding.instance.endOfFrame;
      if (visit.isOver) return;
    }
    _end(visit);
  }

  Future<void> _remake(_Visit visit, {required bool photoHd}) async {
    try {
      final session = await _load(visit);
      if (session == null) return visit.dispose();
      session
        ..setPhotoHd(photoHd: photoHd)
        ..done();
      final made = Completer<EditResult?>();
      void look() {
        if (made.isCompleted) return;
        switch (session.value) {
          case EditSessionState$Closed(:final result):
            made.complete(result);
          case EditSessionState$Editing(:final failure?):
            made.completeError(failure);
          case _:
            break;
        }
      }

      session.addListener(look);
      look();
      final result = await made.future;
      if (result != null) {
        if (!visit.isOver) {
          await visit.page?.prepare(visit.key, EditedPicture.of(result));
        }
        _take(visit, result);
      }
    } on Object catch (error) {
      if (!visit.isOver) _tell(EditNotice$NotFinished(error));
    }
    _end(visit);
  }

  // --- Results ----------------------------------------------------------------

  // Keeps the result of a visit, or deletes it when nobody waits for it.
  void _take(_Visit visit, EditResult result) {
    if (visit.isOver) return _delete(result.files);
    _store(visit.key, result);
  }

  void _store(MediaKey key, EditResult? made) {
    final old = _results.value[key];
    // As it goes without the editor: nothing to keep.
    final result = made != null && made.recipe.isEmpty && !made.settings.photoHd
        ? null
        : made;
    _keepPicture(key, result);
    _results.value = Map.unmodifiable({
      for (final MapEntry(key: other, :value) in _results.value.entries)
        if (other != key) other: value,
      key: ?result,
    });
    _delete(
      {...?old?.files, ...?made?.files}.difference(result?.files ?? const {}),
    );
    onChanged?.call(key, result);
  }

  void _keepPicture(MediaKey key, EditResult? result) {
    final picture = result == null ? null : EditedPicture.of(result);
    if (picture == null) {
      _pictures.remove(key);
    } else {
      _pictures[key] = picture;
    }
  }

  // The host's sweep finds what cannot be deleted now.
  void _delete(Set<RecipeAssetId> names) {
    if (names.isEmpty) return;
    unawaited(
      files.delete(names).onError<Object>((error, stackTrace) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'mpx_ui',
            context: ErrorDescription('while deleting the files of an edit'),
          ),
        );
      }),
    );
  }

  // --- Notices ----------------------------------------------------------------

  void _tell(EditNotice notice) {
    if (_isDisposed) return;
    _noticeEnd?.cancel();
    _notice.value = notice;
    _noticeEnd = Timer(EditSurfaceController.noticeTime, _dismissNotice);
  }

  void _dismissNotice() {
    _noticeEnd?.cancel();
    if (!_isDisposed) _notice.value = null;
  }
}

// One edit, with everything it holds.
final class _Visit {
  _Visit(this.asset, this.policy, this.page)
    : key = PickerCaptureKeys.keyOf(asset);

  final LibraryAsset asset;
  final MediaKey key;
  final EditPolicy policy;
  final CancellationToken cancellation = CancellationToken();
  PickerEditPage? page;

  PickerEditSource? source;
  EditSession? session;
  EditSurfaceController? surface;

  bool isHolding = false;
  bool isFinishing = false;
  bool endsItself = true;
  bool isOver = false;

  // Again for what came after it was over.
  void dispose() {
    if (!isOver) return;
    surface?.dispose();
    surface = null;
    session?.dispose();
    session = null;
    source?.onRelease?.call();
    source = null;
  }
}
