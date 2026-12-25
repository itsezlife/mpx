import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/library/edited_keys.dart';
import 'package:mpx_ui/src/library/excerpt_player_sources.dart';
import 'package:mpx_ui/src/library/picker_captures.dart';
import 'package:mpx_ui/src/library/picker_edit_state.dart';
import 'package:mpx_ui/src/library/picker_video_desk.dart';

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
    this.duration,
  });

  /// The picture of [result]; null when the item is as it was, and for a video
  /// no picture could be read of.
  static EditedPicture? of(EditResult result) {
    final file = result.stillFile;
    if (file == null || result.recipe.isEmpty) return null;
    final key = EditedKeys.keyOf(file);
    final size = EditFrame.of(result.recipe).size;
    final part = result.recipe.video;
    return EditedPicture(
      key: key,
      size: size,
      duration: switch ((result.recipe.source.duration, part?.trim)) {
        (null, _) => null,
        (_, VideoTrim(:final duration)) => duration,
        (final whole, null) => whole,
      },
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

  /// How long an edited video is; null for a photo. The picture is then the
  /// one that stands for the video, which stays a video wherever it shows.
  final Duration? duration;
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
/// ## Videos
///
/// With [videoOf] videos are edited too. The page has their quick controls
/// (the trim, the sound, the quality, the cover) at hand, so a video is open
/// for as long as the page shows it ([show]): that is its [desk], one session
/// the tools enter as well. What is changed counts at once, and its files
/// follow; leaving the page loses none of it. A video that would be too large
/// to send says so there, and [maySend] once more.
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
    this.videoOf,
    this.excerpts,
    this.scenario = EditScenario.attach,
    EditSkin? skin,
    this.policy,
    this.slots = const EditSlots(),
    this.entityPicture,
    this.memory,
    this.textLook,
    this.onChanged,
    Map<MediaKey, EditResult> results = const {},
  }) : assert(
         slots.top == null && slots.bottom == null,
         'The page has the bars, not the editor.',
       ),
       _skin = skin,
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

  /// Gives a video with a surface for it ([PickerEditVideo.ofLibrary] for a
  /// library's); null where videos go as they are. The surface has an effect
  /// chain when `effects` says that a tool needs one: the viewer asked for its
  /// player in the same way, and another wish would start it anew.
  final Future<PickerEditVideo> Function(
    LibraryAsset asset,
    CancellationToken cancellation, {
    required bool effects,
  })?
  videoOf;

  /// Shows a video in the quality the user chooses, a short range of it from
  /// where it stands (`VideoEditPolicy.previewLength`); null where nothing can
  /// make one. Its files play on `PickerEditVideo.players`, whose `sourcesOf`
  /// asks [ExcerptPlayerSources].
  final VideoExcerpts? excerpts;

  /// Where the results go.
  final EditFiles files;

  /// Writes the pictures.
  final PixelEncoder encoder;

  /// What the edit is for.
  final EditScenario scenario;

  final EditSkin? _skin;

  /// The look of the tools at [context]: the host's, or the preset of the
  /// platform ([EditorLook.forEnvironment]).
  EditSkin skinOf(BuildContext context) =>
      _skin ??
      EditorSkin(
        EditorLook.forEnvironment(EditPolicyScope.environmentOf(context)),
      );

  /// Changes the platform's behaviour, as `EditSurface.policy` does.
  final EditPolicy Function(EditPolicy preset)? policy;

  /// The host's content, its face detector and its own prompts; no bars.
  final EditSlots slots;

  /// The pictures of the host's own content.
  final EntityPicture? entityPicture;

  /// Where the tools keep their last choices.
  final EditorMemory? memory;

  /// How the next text looks; when null, as the policy of the entities has it,
  /// in the colour the last text had ([memory]).
  final EntityTextLook? textLook;

  /// Told what came of an item; null when it is as it was again.
  final void Function(MediaKey key, EditResult? result)? onChanged;

  final ValueNotifier<PickerEditState> _state = ValueNotifier(
    const PickerEditState$Idle(),
  );
  final ValueNotifier<Map<MediaKey, EditResult>> _results;
  final Map<MediaKey, EditedPicture> _pictures = {};
  final _Signal _shown = _Signal();
  final ValueNotifier<PickerVideoDesk?> _desk = ValueNotifier(null);
  // The page's, and those that are still at their last files.
  final Set<PickerVideoDesk> _desks = {};
  // The files a desk's undo may bring back, deleted when it is over.
  final Map<PickerVideoDesk, Set<RecipeAssetId>> _leftovers = {};
  final Map<MediaKey, VideoEditRefusal$TooLarge> _refusals = {};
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
  /// once when idle. An edit whose files cannot be made is told of, and not in
  /// the results.
  Future<void> get settled async {
    while (_state.value is! PickerEditState$Idle && !_isDisposed) {
      await (_settled ??= Completer()).future;
    }
    if (_isDisposed) return;
    await Future.wait([for (final desk in _desks) desk.save()]);
  }

  /// The video on the page, open for its controls; null while the page shows
  /// something else.
  ValueListenable<PickerVideoDesk?> get desk => _desk;

  /// Tells when an item is shown otherwise: by its [pictureOf] or [sizeOf].
  Listenable get shown => _shown;

  /// How the item [key] is shown; null when it is not edited.
  EditedPicture? pictureOf(MediaKey key) => _pictures[key];

  /// The size the item [key] is shown at with its edit, in the original's
  /// pixels: what is on the page is ahead of its files. Null when it is as it
  /// was.
  Size? sizeOf(MediaKey key) => switch (_deskOf(key)) {
    PickerVideoDesk(isChanged: true, :final size?) => size,
    PickerVideoDesk(isOpen: true) => null,
    _ => _pictures[key]?.size,
  };

  PickerVideoDesk? _deskOf(MediaKey key) => switch (_desk.value) {
    final desk? when desk.key == key => desk,
    _ => null,
  };

  /// Whether the items [keys] can be sent as they are edited. When one is a
  /// video that would be too large, the user is told and it is false.
  bool maySend(Iterable<MediaKey> keys) {
    for (final key in keys) {
      if (_refusals[key] case final refusal?) {
        tell(EditNotice$VideoRefused(refusal));
        return false;
      }
    }
    return true;
  }

  /// Whether the photo [key] goes in high quality.
  bool photoHdOf(MediaKey key) => switch (_state.value) {
    PickerEditState$Busy(key: final busy, :final photoHd?) when busy == key =>
      photoHd,
    _ => _results.value[key]?.settings.photoHd ?? false,
  };

  /// What [asset] is for the tools; null for what is not edited here: an
  /// animated picture, a video without [videoOf], and one that turned out to be
  /// more than this device can encode, which the user was told.
  EditSourceKind? kindOf(LibraryAsset asset) => switch (asset.kind) {
    _ when asset.has(LibraryAssetSubtype.animated) => null,
    _ when _fixed.contains(PickerCaptureKeys.keyOf(asset)) => null,
    LibraryAssetKind.photo => EditSourceKind.photo,
    LibraryAssetKind.video when videoOf != null => EditSourceKind.video,
    _ => null,
  };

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

  /// The tools a page's row has a button for: those of [toolsFor] but for the
  /// quick controls of a video, which the page has at hand.
  Set<EditTool> entriesFor(LibraryAsset asset, EditPolicy policy) => {
    for (final tool in toolsFor(asset, policy))
      if (EditMode.of(tool) != EditMode.video) tool,
  };

  /// Whether the page of [asset] has a video's quick controls under [policy].
  /// Not for one that could not be opened.
  bool hasControls(LibraryAsset asset, EditPolicy policy) =>
      kindOf(asset) == EditSourceKind.video &&
      !scenario.frame.isLocked &&
      !(_deskOf(PickerCaptureKeys.keyOf(asset))?.hasFailed ?? false) &&
      toolsFor(
        asset,
        policy,
      ).any((tool) => EditMode.of(tool) == EditMode.video);

  /// Whether a tool of the video [asset] changes colours under [policy], which
  /// takes a player with an effect chain.
  bool usesEffects(LibraryAsset asset, EditPolicy policy) =>
      kindOf(asset) == EditSourceKind.video &&
      toolsFor(
        asset,
        policy,
      ).any((tool) => EditMode.of(tool) == EditMode.colour);

  /// Whether the photo [asset] has a choice of quality under [policy].
  bool offersPhotoHd(LibraryAsset asset, EditPolicy policy) =>
      scenario.hdOutput != null &&
      kindOf(asset) == EditSourceKind.photo &&
      toolsFor(asset, policy).contains(EditTool.quality);

  /// Stops what is under way without a result and releases the editor. No file
  /// is deleted.
  void dispose() {
    if (_isDisposed) return;
    if (_visit case final visit?) _end(visit);
    _isDisposed = true;
    _noticeEnd?.cancel();
    _desk.dispose();
    for (final desk in {..._desks}) {
      desk
        ..removeListener(_onDesk)
        ..dispose();
    }
    _shown.dispose();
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
        !entriesFor(asset, policy).contains(tool)) {
      return false;
    }
    final visit = _Visit(asset, policy, page);
    if (!page.hold(() => _back(visit))) return false;
    visit.isHolding = true;
    _begin(visit, PickerEditState$Opening(visit.key, tool));
    if (kindOf(asset) == EditSourceKind.video) {
      show(asset, policy: policy);
      visit.desk = _desk.value;
    }
    unawaited(
      _open(visit, tool, timing ?? _skin?.timing ?? const EditSwitchTiming()),
    );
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
    if (visit.surface case final surface?) {
      // The tool is left: the visit is over in a moment, the desk is not.
      if (visit.desk != null &&
          surface.value.isResting &&
          surface.value.tool == null) {
        return true;
      }
      return surface.back();
    }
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
    // One session at a time makes the results of an item.
    if (_deskOf(key) != null) closeDesk();
    try {
      await _deskEnds(key);
      final item = await _itemOf(visit, kind);
      if (!visit.isOver && context.mounted) {
        final last = _results.value[key];
        final result = await MediaEditor.open(
          context,
          item: item,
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
          skin: _skin,
          qualityPreview: (session) => _previewIn(visit, session),
        );
        if (result != null) _take(visit, result);
      }
    } on Object catch (error, stackTrace) {
      if (!visit.isOver) {
        EditOp.notOpened.report(error, stackTrace, what: 'item');
        tell(EditNotice$NotOpened(error));
      }
    }
    _end(visit);
    return _isDisposed ? null : _results.value[key];
  }

  /// Lets the item [key] go, with the files of its edit: it was taken out of
  /// what is sent. An edit of it that is open ends without a result.
  void drop(MediaKey key) {
    if (_isDisposed) return;
    if (_visit case final visit? when visit.key == key) _end(visit);
    final policy = _deskOf(key) == null ? null : _deskPolicy;
    for (final desk in {..._desks}) {
      if (desk.key == key) desk.discard();
    }
    final asset = _deskOf(key)?.asset;
    if (asset != null) _desk.value = null;
    if (_results.value.containsKey(key)) _store(key, null);
    _refusals.remove(key);
    // It is on the page still, as it was.
    if (asset != null) show(asset, policy: policy!);
  }

  /// The [page] goes: a tool open on it ends without a result, which the user
  /// is told when it had changes ([EditLeftOpen]), and what the user finished
  /// is made without the page. A video on it is let go with
  /// [closeDesk].
  void leave(PickerEditPage page) {
    if (_visit case final visit? when identical(visit.page, page)) {
      final session = visit.surface?.session;
      switch (_state.value) {
        // The quality is made without the page.
        case PickerEditState$Busy():
          visit.page = null;
        // The tool was accepted; its result is on its way, or begins now.
        case PickerEditState$Open()
            when visit.desk == null &&
                visit.endsItself &&
                (session!.value is EditSessionState$Finishing ||
                    _isAccepted(session) && session.done()):
          visit
            ..page = null
            ..isHolding = false;
          _state.value = PickerEditState$Busy(visit.key);
        case _:
          // Not at once: a page tells of this while it is torn down.
          if (visit.isLosing) {
            scheduleMicrotask(
              () => tell(const EditNotice$NotFinished(EditLeftOpen())),
            );
          }
          _end(visit);
      }
    }
  }

  static bool _isAccepted(EditSession session) => switch (session.value) {
    EditSessionState$Editing(tool: null, :final hasChanges) => hasChanges,
    _ => false,
  };

  // --- The video on the page --------------------------------------------------

  EditPolicy? _deskPolicy;

  /// The page rests on [asset]: a video with quick controls under [policy] is
  /// opened for them, and the one before is let go as by [closeDesk]. The same
  /// one again changes nothing. Not during a build.
  void show(LibraryAsset asset, {required EditPolicy policy}) {
    if (_isDisposed || _deskOf(PickerCaptureKeys.keyOf(asset)) != null) return;
    final opens =
        kindOf(asset) == EditSourceKind.video &&
        toolsFor(asset, policy).isNotEmpty;
    _deskPolicy = policy;
    _turnTo(opens ? _deskFor(asset, policy) : null);
  }

  /// The page goes, or shows nothing yet: what was changed of the video on it
  /// is saved, and its player given back. Not during a build.
  void closeDesk() => _turnTo(null);

  void _turnTo(PickerVideoDesk? next) {
    final last = _isDisposed ? null : _desk.value;
    if (last == null && next == null) return;
    _desk.value = next;
    if (last != null) unawaited(last.close());
    _shown.tell();
  }

  PickerVideoDesk _deskFor(LibraryAsset asset, EditPolicy policy) {
    final key = PickerCaptureKeys.keyOf(asset);
    // Paged back at once: the last one makes the edit this one begins with.
    final before = _deskEnds(key);
    final desk = PickerVideoDesk(
      asset: asset,
      slots: slots,
      onNotice: (notice) => _tellOf(key, notice),
      onSaved: (result) => _store(key, result),
      excerpts: excerpts,
      editsOf: (session) => switch (_results.value[key]) {
        final result? => _editsIn(result),
        null => _untouched(session),
      },
      open: (cancellation) async {
        await before;
        return videoOf!(
          asset,
          cancellation,
          effects: usesEffects(asset, policy),
        );
      },
      sessionOf: (video) => _sessionOver(
        EditItem.video(
          surface: video.surface,
          source: video.source,
          sourceBytes: video.sourceBytes,
        ),
        key,
        policy,
      ),
    )..addListener(_onDesk);
    _desks.add(desk);
    unawaited(
      desk.closed.then((_) {
        if (!_desks.remove(desk) || _isDisposed) return;
        desk
          ..removeListener(_onDesk)
          ..dispose();
        _delete(
          {
            ...?_leftovers.remove(desk),
          }.difference(_results.value[key]?.files ?? const {}),
        );
      }),
    );
    return desk;
  }

  // For an editor of its own, which has no desk.
  SessionQualityPreview _previewIn(_Visit visit, EditSession session) =>
      visit.preview = SessionQualityPreview(
        session: session,
        previewOf: (video) => switch (visit.video) {
          final opened? => PickerVideoDesk.previewOf(
            opened,
            video,
            excerpts: excerpts,
          ),
          null => null,
        },
        editsOf: _editsIn,
        onSaved: (result) => visit.made.addAll(result.files),
      );

  // Null in a browser, which has no paths.
  String? get _directory {
    final name = RecipeAssetId('excerpt');
    final path = files.pathOf(name);
    return path?.substring(0, path.length - name.value.length - 1);
  }

  PreparationEdits? _editsIn(EditResult result) => switch (_directory) {
    final directory? => PreparationEdits(
      recipe: result.recipe,
      settings: result.settings,
      overlay: result.overlay,
      motion: result.motion,
      directory: directory,
    ),
    null => null,
  };

  // Of a video nothing was done to: it goes at the step it opens with.
  PreparationEdits? _untouched(EditSession session) =>
      switch ((_directory, session.recipe.value, session.video)) {
        (final directory?, final recipe?, final video?) => PreparationEdits(
          recipe: recipe,
          settings: video.settingsOver(session.settings.value),
          directory: directory,
        ),
        _ => null,
      };

  Future<void> _deskEnds(MediaKey key) => Future.wait([
    for (final desk in _desks)
      if (desk.key == key) desk.closed,
  ]);

  void _onDesk() {
    if (_desk.value case final desk? when desk.isOpen) {
      if (desk.refusal case final refusal?) {
        _refusals[desk.key] = refusal;
      } else {
        _refusals.remove(desk.key);
      }
    }
    _shown.tell();
  }

  // The videos that go as they are, whatever the user would.
  final Set<MediaKey> _fixed = {};

  void _tellOf(MediaKey key, EditNotice notice) {
    if (notice case EditNotice$NotOpened(error: VideoNotEncodable())) {
      _fixed.add(key);
    }
    tell(notice);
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
    if (visit.desk?.isInTool ?? false) {
      visit.surface?.session.cancelTool();
      visit.desk!.isInTool = false;
    }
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
    unawaited(_sweep(visit));
  }

  // What was made for a preview only; the item may have some of it.
  Future<void> _sweep(_Visit visit) async {
    final preview = visit.preview;
    if (preview == null) return;
    final kept = _results.value[visit.key]?.files;
    await preview.close();
    _delete(
      visit.made
          .difference(kept ?? const {})
          .difference(_results.value[visit.key]?.files ?? const {}),
    );
  }

  Future<EditItem> _itemOf(_Visit visit, EditSourceKind kind) async {
    if (kind == EditSourceKind.video) {
      final video = visit.video = await videoOf!(
        visit.asset,
        visit.cancellation,
        effects: usesEffects(visit.asset, visit.policy),
      );
      return EditItem.video(
        surface: video.surface,
        source: video.source,
        sourceBytes: video.sourceBytes,
      );
    }
    final source = visit.source = await sourceOf(
      visit.asset,
      visit.cancellation,
    );
    return EditItem.photo(source.photo, kind: kind);
  }

  // The page has a video's quick controls, which are made for the behaviour of
  // a phone: the cover is chosen apart from the play handle, and the steps are
  // opened. A video whose frame is fixed has the editor's own.
  EditPolicy _videoOver(EditPolicy policy) =>
      policy.video != null ||
          scenario.frame.isLocked ||
          policy.session.videoHere != VideoEditPolicy.$Desktop
      ? policy
      : policy.copyWith(video: () => VideoEditPolicy.$IOS);

  EditSession _sessionOver(EditItem item, MediaKey key, EditPolicy policy) {
    final last = _results.value[key];
    return EditSession(
      item: item,
      brief: policy.briefFor(scenario, item.kind),
      files: files,
      encoder: encoder,
      saved: last?.encoded,
      settings: last?.settings ?? const ExportSettings(),
      policy: _videoOver(policy).session,
      entityPicture: entityPicture,
      memory: memory,
      textLook: textLook,
    );
  }

  // The session of [visit], loaded; null when the visit ended first.
  Future<EditSession?> _load(_Visit visit) async {
    if (visit.desk case final desk?) {
      if (await desk.opened) return visit.isOver ? null : desk.session;
      // The desk said why.
      if (!visit.isOver) _end(visit);
      return null;
    }
    final item = await _itemOf(visit, EditSourceKind.photo);
    if (visit.isOver) return null;
    final session = visit.session = _sessionOver(item, visit.key, visit.policy);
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
    } on Object catch (error, stackTrace) {
      if (!visit.isOver) {
        EditOp.notOpened.report(error, stackTrace, what: 'item');
        tell(EditNotice$NotOpened(error));
        _end(visit);
      }
      return visit.dispose();
    }
    if (session == null || visit.isOver) return visit.dispose();
    if (visit.desk case final desk?) {
      desk
        ..back()
        ..isInTool = true;
    }
    final surface = visit.surface = EditSurfaceController(
      session: session,
      slots: slots,
      // The page is what the edit rests in: with no tool it ends.
      policy: visit.policy.copyWith(restsInCrop: false),
      timing: timing,
      memory: memory,
    );
    unawaited(surface.ended.then((result) => _land(visit, result)));
    if (!surface.enter(tool)) return _end(visit);
    visit.listen(() => _follow(visit));
    _state.value = PickerEditState$Open(visit.key, surface);
  }

  void _follow(_Visit visit) {
    if (visit.isOver) return;
    final surface = visit.surface!;
    if (surface.isOver) return;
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
        scheduleMicrotask(
          () =>
              unawaited(visit.desk == null ? _leave(visit) : _leaveDesk(visit)),
        );
      case _:
        break;
    }
  }

  // The tool was left and the picture is back in its place: the edit is made.
  Future<void> _leave(_Visit visit) async {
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

  // As [_leave], for a video: its session goes on under the page's controls.
  Future<void> _leaveDesk(_Visit visit) async {
    final surface = visit.surface!;
    if (visit.isOver || !surface.value.isResting) return;
    if (surface.value.tool != null || !visit.desk!.isInTool) return;
    visit.desk!.isInTool = false;
    // The page has the size of the new crop in one frame, and its canvas the
    // place of the picture in the next.
    for (var i = 0; i < 2; i++) {
      SchedulerBinding.instance.scheduleFrame();
      await SchedulerBinding.instance.endOfFrame;
    }
    _end(visit);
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
    } on Object catch (error, stackTrace) {
      if (!visit.isOver) {
        EditOp.notFinished.report(error, stackTrace, what: 'photo');
        tell(EditNotice$NotFinished(error));
      }
    }
    _end(visit);
  }

  // --- Results ----------------------------------------------------------------

  // Keeps the result of a visit, or deletes it when nobody waits for it.
  void _take(_Visit visit, EditResult result) {
    if (visit.isOver) return _delete(result.files);
    final before = _results.value[visit.key]?.motionLoss;
    _store(visit.key, result);
    if (result.motionLoss case final loss? when loss != before) {
      tell(EditNotice$MotionLost(loss));
    }
  }

  void _store(MediaKey key, EditResult? made) {
    final old = _results.value[key];
    // As it goes without the editor: nothing to keep. A video without an edit
    // has a result only for the quality the user chose.
    final result =
        made != null &&
            made.recipe.isEmpty &&
            made.recipe.source.duration == null &&
            !made.settings.photoHd
        ? null
        : made;
    _keepPicture(key, result);
    _results.value = Map.unmodifiable({
      for (final MapEntry(key: other, :value) in _results.value.entries)
        if (other != key) other: value,
      key: ?result,
    });
    final gone = {
      ...?old?.files,
      ...?made?.files,
    }.difference(result?.files ?? const {});
    final desk = _desks.where((desk) => desk.key == key).lastOrNull;
    if (desk == null) {
      _delete(gone);
    } else {
      (_leftovers[desk] ??= {}).addAll(gone);
    }
    _shown.tell();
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
        EditOp.fileNotDeleted.report(error, stackTrace);
      }),
    );
  }

  // --- Notices ----------------------------------------------------------------

  /// Shows [notice] on the page, in place of the one that is up.
  void tell(EditNotice notice) {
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
  PickerEditVideo? video;
  // The video on the page, whose session the visit is in; the editor's.
  PickerVideoDesk? desk;
  EditSession? session;
  EditSurfaceController? surface;

  // Of an editor of its own, with the files made for it.
  SessionQualityPreview? preview;
  final Set<RecipeAssetId> made = {};

  bool isHolding = false;
  bool isFinishing = false;
  bool endsItself = true;
  bool isOver = false;

  /// Whether ending it now loses something the user did. A video on the page
  /// keeps what was accepted, and a photo's visit is one edit.
  bool get isLosing => switch (surface?.session.value) {
    EditSessionState$Editing(:final hasChanges, :final hasToolChanges) =>
      desk == null ? hasChanges : hasToolChanges,
    EditSessionState$Finishing() => desk == null,
    _ => false,
  };

  // An excerpt reads the original.
  Future<void> _giveBack(PickerEditVideo video) async {
    if (preview case final preview?) await preview.close();
    video.onRelease?.call();
  }

  VoidCallback? _listener;

  void listen(VoidCallback listener) {
    _listener = listener;
    surface!
      ..addListener(listener)
      ..session.addListener(listener);
  }

  // Again for what came after it was over.
  void dispose() {
    if (!isOver) return;
    if (_listener case final listener?) {
      // A desk's session goes on.
      surface?.session.removeListener(listener);
      _listener = null;
    }
    surface?.dispose();
    surface = null;
    session?.dispose();
    session = null;
    source?.onRelease?.call();
    source = null;
    if (video case final video?) unawaited(_giveBack(video));
    video = null;
  }
}

final class _Signal extends ChangeNotifier {
  bool _isDisposed = false;

  void tell() {
    if (!_isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
