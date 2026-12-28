import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_ui/src/library/excerpt_player_sources.dart';
import 'package:mpx_ui/src/library/picker_captures.dart';
import 'package:mpx_ui/src/library/picker_editor.dart';
import 'package:mpx_ui/src/video/player_video_surface.dart';
import 'package:mpx_ui/src/viewer/gallery_source.dart';
import 'package:mpx_ui/src/viewer/viewer_video_host.dart';

/// A video as a picker's editor works on it, held while its page shows.
@immutable
final class PickerEditVideo {
  /// Creates the video; [onRelease] runs when nothing plays or reads it any
  /// more, and gives [surface] back.
  const PickerEditVideo({
    required this.surface,
    required this.source,
    this.sourceBytes,
    this.path,
    this.players,
    this.onRelease,
  });

  /// Where it plays. On a viewer's page this is the viewer's own player, so
  /// that it goes on in its place.
  final VideoSurface surface;

  /// The file, as a transcoder reads it.
  final SourceVideo source;

  /// The file's size, when it is known.
  final int? sourceBytes;

  /// The path of the untouched original until [onRelease], and the [players]
  /// its excerpts play on. With both, and `PickerEditor.excerpts`, the user
  /// sees the quality that is chosen.
  final String? path;

  /// See [path].
  final PlayerPool? players;

  /// Gives back what holds it.
  final VoidCallback? onRelease;

  /// The video [asset] of [library] on its player of [players], the viewer's
  /// pool. [probe] reads the file, as a transcoder does.
  ///
  /// [effects] is what `PickerEditor.videoOf` was called with.
  static Future<PickerEditVideo> ofLibrary(
    MediaLibrary library,
    LibraryAsset asset,
    CancellationToken cancellation, {
    required PlayerPool players,
    required Future<SourceVideo> Function(String path) probe,
    required bool effects,
  }) async {
    final lease = await library.original(asset.id, cancellation: cancellation);
    try {
      final source = await probe(lease.path);
      final surface = PlayerVideoSurface(
        pool: players,
        key: PickerCaptureKeys.keyOf(asset),
        effects: effects,
      );
      return PickerEditVideo(
        surface: surface,
        source: source,
        sourceBytes: asset.byteSize,
        path: lease.path,
        players: players,
        onRelease: () {
          surface.release();
          unawaited(lease.release());
        },
      );
    } on Object {
      unawaited(lease.release());
      rethrow;
    }
  }
}

/// The video on a picker's page, open for its controls: one session for as
/// long as the page shows it, which the tools enter too.
///
/// What the user changes counts at once. The desk makes the files of it a
/// moment after the last change ([quiet]), when a tool is left and when the
/// page goes, and stays until they are made, so nothing is lost by leaving.
///
/// With `excerpts` a quality the user chooses is shown once its files are made
/// ([excerpt], `VideoQualityPreview`). Entering a tool, turning the page and
/// closing the steps end that, and nothing waits for it.
///
/// It tells when it is open or has failed, when a tool is entered or left,
/// when the size of the picture is another, and when what [leads], [refusal],
/// [hold], [isChanged] or [excerpt] say is.
///
/// A `PickerEditor` makes it (`PickerEditor.desk`).
final class PickerVideoDesk extends ChangeNotifier {
  /// Opens [asset]: [open] gives the video, [sessionOf] the session on it.
  /// [onSaved] is given each result, [onNotice] each word to the user.
  PickerVideoDesk({
    required this.asset,
    required Future<PickerEditVideo> Function(CancellationToken cancellation)
    open,
    required EditSession Function(PickerEditVideo video) sessionOf,
    required this.onSaved,
    required this.onNotice,
    this.slots = const EditSlots(),
    this.excerpts,
    this.editsOf,
  }) {
    unawaited(_open(open, sessionOf));
  }

  /// How long nothing changes before the files are made.
  static const Duration quiet = Duration(milliseconds: 400);

  /// How long a chosen quality stands before it is made to be shown: the user
  /// waits for it, and a finger that slides over the steps makes none.
  static const Duration previewQuiet = Duration(milliseconds: 50);

  /// The item.
  final LibraryAsset asset;

  /// Its key, as the selection holds it.
  late final MediaKey key = PickerCaptureKeys.keyOf(asset);

  /// Takes what came of the edit.
  final ValueChanged<EditResult> onSaved;

  /// Shows a word to the user.
  final ValueChanged<EditNotice> onNotice;

  /// The host's content, for a cover of its own.
  final EditSlots slots;

  /// Makes a range of the video as it would be sent; null to show none.
  final VideoExcerpts? excerpts;

  /// What sending the video now would apply, once all of the session is in the
  /// last result, or there is nothing to have one of; null where it cannot be
  /// told.
  final PreparationEdits? Function(EditSession session)? editsOf;

  final CancellationToken _cancellation = CancellationToken();
  final Completer<bool> _opened = Completer();
  final Completer<void> _closed = Completer();
  PickerEditVideo? _video;
  EditSession? _session;
  EditVideoControls? _controls;
  VideoQualityPreview? _preview;
  bool _hasFailed = false;
  bool _isInTool = false;
  bool _isDisposed = false;
  bool _isClosing = false;

  // What the last result has.
  EditRecipe? _savedRecipe;
  CompressionPreset? _savedStep;
  Timer? _quiet;
  Future<bool>? _saving;

  /// The session; null until [isOpen].
  EditSession? get session => _session;

  /// The quick controls; null until [isOpen], and where there are none.
  EditVideoControls? get controls => _controls;

  /// Whether the video is open.
  bool get isOpen => _session != null;

  /// Whether it could not be opened: it goes as it is.
  bool get hasFailed => _hasFailed;

  /// Completes when it is open (true), or will not be.
  Future<bool> get opened => _opened.future;

  /// Completes when everything is made and given back.
  Future<void> get closed => _closed.future;

  /// Whether a tool is open over it: the page keeps its size meanwhile, and
  /// nothing is saved.
  bool get isInTool => _isInTool;
  set isInTool(bool value) {
    if (value == _isInTool || _isDisposed) return;
    _isInTool = value;
    if (value) _preview?.stop();
    _follow(isNews: true);
    // What was accepted is made at once: the user is done with it.
    if (!value) unawaited(save());
  }

  Size? _size;

  /// The size of the picture with its crop, in the original's pixels; null
  /// until [isOpen].
  Size? get size => _size;

  /// Whether the picture itself is edited, so the player's own does not do.
  bool get isChanged => _shown.isChanged;

  /// Whether the edit says how the video plays: in a tool, while something of
  /// the controls is open or held, cut, or without its sound.
  bool get leads => _shown.leads;

  /// Why the video cannot be sent as it is, or null.
  VideoEditRefusal$TooLarge? get refusal => _shown.refusal;

  /// How a held handle, or the choice of a cover, holds the video still; null
  /// while neither does. Nothing lies over the picture while a cover is chosen.
  ViewerVideoHold? get hold => _shown.hold;

  ({
    bool isChanged,
    bool leads,
    VideoEditRefusal$TooLarge? refusal,
    ViewerVideoHold? hold,
  })
  _shown = (isChanged: false, leads: false, refusal: null, hold: null);

  /// The video in the quality the user chose, and whether it is shown in place
  /// of the picture. Until then it lies beneath, to be there at once. Null
  /// while there is none.
  (VideoSurface surface, {bool isShown})? get excerpt => _excerpt;
  (VideoSurface surface, {bool isShown})? _excerpt;

  /// The frame the video stands on in that quality, and whether it is shown in
  /// place of the picture; until the [excerpt] is there.
  (VideoSurface surface, {bool isShown})? get still => _still;
  (VideoSurface surface, {bool isShown})? _still;

  /// What will be sent; null until [isOpen].
  VideoOutput? get output => _session?.video?.value.output;

  /// Whether something finished is in no result yet.
  bool get isUnsaved =>
      isOpen &&
      !_isInTool &&
      (_session!.recipe.value != _savedRecipe ||
          _session!.video!.chosenStep != _savedStep);

  // --- Opening ----------------------------------------------------------------

  Future<void> _open(
    Future<PickerEditVideo> Function(CancellationToken cancellation) open,
    EditSession Function(PickerEditVideo video) sessionOf,
  ) async {
    EditSession? session;
    try {
      final video = _video = await open(_cancellation);
      if (!_cancellation.isCancelled) {
        session = sessionOf(video);
        final state = await session.loaded;
        if (state case EditSessionState$Failed(:final error)) {
          Error.throwWithStackTrace(error, StackTrace.current);
        }
      }
    } on Object catch (error, stackTrace) {
      session?.dispose();
      session = null;
      _hasFailed = true;
      if (!_cancellation.isCancelled) {
        EditOp.notOpened.report(error, stackTrace, what: 'video');
        onNotice(EditNotice$NotOpened(error));
      }
    }
    final video = session?.video;
    if (session == null || video == null || _cancellation.isCancelled) {
      session?.dispose();
      _opened.complete(false);
      _release();
      if (!_isDisposed) notifyListeners();
      return;
    }
    _session = session;
    _savedRecipe = session.recipe.value;
    _savedStep = video.chosenStep;
    _controls = EditVideoControls.of(session, onNotice: onNotice, slots: slots);
    // It stands on a frame that is sent.
    if (video.value.part?.trim case VideoTrim(
      :final start,
    ) when !_video!.surface.state.value.playing) {
      _video!.surface.seekTo(start);
    }
    _preview = previewOf(_video!, video, excerpts: excerpts)
      ?..addListener(_onPreview);
    session.addListener(_follow);
    session.recipe.addListener(_follow);
    video.addListener(_follow);
    _opened.complete(true);
    _follow(isNews: true);
  }

  /// What shows [video] in a chosen quality, where [excerpts] are made of it;
  /// null where [opened] has no file or no players for them.
  static VideoQualityPreview? previewOf(
    PickerEditVideo opened,
    VideoEditController video, {
    required VideoExcerpts? excerpts,
  }) {
    final PickerEditVideo(:path, :players) = opened;
    if (excerpts == null || path == null || players == null) return null;
    return VideoQualityPreview(
      video: video,
      path: path,
      excerpts: excerpts,
      open: (file) {
        final surface = PlayerVideoSurface.companion(
          pool: players,
          key: ExcerptPlayerSources.keyOf(file),
        );
        return QualityPreviewPlayer(
          surface: surface,
          // The frame without it comes first.
          release: () => _afterFrame(surface.release),
        );
      },
    );
  }

  void _onPreview() {
    final QualityPreviewPhase(:excerpt, :still) = _preview!.value;
    if (excerpt == _excerpt && still == _still) return;
    _excerpt = excerpt;
    _still = still;
    if (!_isDisposed) notifyListeners();
  }

  static Future<void> _afterFrame(VoidCallback call) {
    final done = Completer<void>();
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        call();
        done.complete();
      })
      ..scheduleFrame();
    return done.future;
  }

  bool get _isPreviewWaiting => _preview?.value is QualityPreviewPhase$Chosen;

  // --- While it is open -------------------------------------------------------

  void _follow({bool isNews = false}) {
    if (_isDisposed) return;
    final session = _session;
    final recipe = session?.recipe.value;
    final video = session?.video;
    if (session == null || recipe == null || video == null) return;
    final value = video.value;
    final size = _isInTool && _size != null ? _size : EditFrame.of(recipe).size;
    final shown = (
      isChanged:
          _isInTool ||
          recipe.geometry != null ||
          recipe.adjust != null ||
          recipe.paint != null ||
          recipe.entities != null,
      leads:
          _isInTool ||
          value.phase is! VideoEditPhase$Idle ||
          recipe.video?.trim != null ||
          value.isMuted,
      refusal: switch (value.refusal) {
        final VideoEditRefusal$TooLarge refusal => refusal,
        _ => null,
      },
      hold: switch (value.phase) {
        VideoEditPhase$Dragging() => ViewerVideoHold(
          isPlaying: video.isPlaying,
        ),
        VideoEditPhase$PickingCover() => ViewerVideoHold(
          isPlaying: video.isPlaying,
          hidesPlay: true,
        ),
        VideoEditPhase$ChoosingQuality(isWaiting: true) =>
          const ViewerVideoHold(isPlaying: false, isBusy: true),
        VideoEditPhase$Idle() || VideoEditPhase$ChoosingQuality() => null,
      },
    );
    final wasRefused = refusal != null;
    if (isNews || size != _size || shown != _shown) {
      _size = size;
      _shown = shown;
      notifyListeners();
    }
    if (refusal case final refusal? when !wasRefused && !_isInTool) {
      onNotice(EditNotice$VideoRefused(refusal));
    }
    _quiet?.cancel();
    if (isUnsaved || _isPreviewWaiting) {
      _quiet = Timer(_isPreviewWaiting ? previewQuiet : quiet, _saveAtRest);
    }
  }

  void _saveAtRest() {
    final state = _session?.value;
    // The end of what is going on tells again.
    if (state is! EditSessionState$Editing || state.isBusy) return;
    unawaited(
      save().then((isSaved) {
        // Later changes ask again.
        if (_isDisposed || !_isPreviewWaiting) return;
        if (!isSaved) return _preview!.stop();
        if (isUnsaved) return;
        final edits = editsOf?.call(_session!);
        edits == null ? _preview!.stop() : _preview!.begin(edits);
      }),
    );
  }

  /// Closes the quality steps or the choice of a cover, whichever is open;
  /// false when neither is.
  bool back() => _session?.video?.closeOpen() ?? false;

  // --- Saving -----------------------------------------------------------------

  /// Makes the files of what is finished now, and of what is finished while
  /// they are made: once it completes the last edit is in a result. At once
  /// when there is nothing to make.
  ///
  /// False when that failed: the edit is there still, and the next change or
  /// call tries again.
  Future<bool> save() async {
    _quiet?.cancel();
    // One under way may be of an earlier edit.
    if (_saving case final saving?) await saving;
    while (!_isDisposed && isUnsaved) {
      final before = (_savedRecipe, _savedStep);
      if (!await (_saving ??= _save().whenComplete(() => _saving = null))) {
        return false;
      }
      // What moves is not finished, so no run takes it in: its end saves.
      if (before == (_savedRecipe, _savedStep)) break;
    }
    return true;
  }

  Future<bool> _save() async {
    final session = _session!;
    final step = session.video!.chosenStep;
    try {
      final result = await session.save(cancellation: _cancellation);
      if (_cancellation.isCancelled) return false;
      _savedRecipe = result.recipe;
      _savedStep = step;
      onSaved(result);
      return true;
    } on Object catch (error, stackTrace) {
      if (!_cancellation.isCancelled) {
        EditOp.notFinished.report(error, stackTrace, what: 'video');
        onNotice(EditNotice$NotFinished(error));
      }
      return false;
    }
  }

  // --- The end ----------------------------------------------------------------

  /// The page goes: what is finished is saved, then everything is given back.
  /// What was done in a tool that is open is lost, and told.
  Future<void> close() async {
    if (_isClosing) return closed;
    _isClosing = true;
    if (isOpen) {
      _session!.video!.closeOpen();
      if (_isInTool) {
        // Not accepted, so it does not count.
        if (_session!.value case EditSessionState$Editing(
          hasToolChanges: true,
        )) {
          onNotice(const EditNotice$NotFinished(EditLeftOpen()));
        }
        _session!.cancelTool();
        isInTool = false;
      }
      await save();
    }
    discard();
    return closed;
  }

  /// Gives everything back without saving.
  void discard() {
    if (_cancellation.isCancelled) return;
    _isClosing = true;
    _quiet?.cancel();
    _cancellation.cancel();
    final session = _session;
    // Still opening: what comes of it is given back when it comes.
    if (session == null) {
      if (_opened.isCompleted) _release();
      return;
    }
    session
      ..removeListener(_follow)
      ..recipe.removeListener(_follow)
      ..video!.removeListener(_follow);
    final preview = _preview?..dispose();
    _preview = null;
    _session = null;
    _controls = null;
    if (!_isDisposed) notifyListeners();
    // The widgets on it go with the next frame, and before it.
    unawaited(
      _afterFrame(session.dispose).then((_) async {
        // It reads the original.
        await preview?.released;
        _release();
      }),
    );
  }

  void _release() {
    _video?.onRelease?.call();
    _video = null;
    if (!_closed.isCompleted) _closed.complete();
  }

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    discard();
    super.dispose();
  }
}

/// The picture of a [PickerVideoDesk] with its edit, playing or standing,
/// filling its place. It takes no fingers.
class PickerDeskPicture extends StatefulWidget {
  /// Shows what [session] edits.
  const PickerDeskPicture({required this.session, super.key});

  /// The desk's session.
  final EditSession session;

  @override
  State<PickerDeskPicture> createState() => _PickerDeskPictureState();
}

class _PickerDeskPictureState extends State<PickerDeskPicture> {
  late EditCanvasController _canvas = _canvasOf();

  EditCanvasController _canvasOf() =>
      EditCanvasController(frame: EditFrame.of(widget.session.recipe.value!));

  @override
  void didUpdateWidget(PickerDeskPicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.session, widget.session)) return;
    _letGo(_canvas);
    _canvas = _canvasOf();
  }

  @override
  void dispose() {
    _letGo(_canvas);
    super.dispose();
  }

  // The canvas is left in a microtask after its widget goes.
  static void _letGo(EditCanvasController canvas) =>
      SchedulerBinding.instance.addPostFrameCallback((_) => canvas.dispose());

  @override
  Widget build(BuildContext context) {
    final EditSession(:preview, :brief, :settings) = widget.session;
    return IgnorePointer(
      child: EditCanvas(
        controller: _canvas,
        preview: preview!,
        clip: brief.outputFor(settings.value).clip,
      ),
    );
  }
}

// The picture of a desk and its excerpt, the one that shows on top. Both are
// always drawn: a player's frames may come only while they are.
class _DeskPicture extends StatelessWidget {
  const _DeskPicture(this.desk);

  final PickerVideoDesk desk;

  @override
  Widget build(BuildContext context) {
    final PickerVideoDesk(:excerpt, :still, :session) = desk;
    final own = KeyedSubtree(
      key: const ValueKey('own'),
      child: desk.isChanged
          ? PickerDeskPicture(session: session!)
          : session!.video!.surface.buildPicture(context),
    );
    List<Widget> layers({required bool isShown}) => [
      for (final layer in [excerpt, still])
        if (layer case (
          final surface,
          isShown: final isOver,
        ) when isOver == isShown)
          KeyedSubtree(
            key: ObjectKey(surface),
            child: IgnorePointer(child: surface.buildPicture(context)),
          ),
    ];
    return Stack(
      fit: StackFit.expand,
      children: [...layers(isShown: false), own, ...layers(isShown: true)],
    );
  }
}

/// The [PickerEditor] of a picker as the viewer's [ViewerVideoHost]: the
/// player of the video on the page is shared with its desk, and an edited one
/// shows edited.
final class PickerVideoHost implements ViewerVideoHost {
  /// Creates the host. [policy] says which tools there are.
  const PickerVideoHost(
    this.editor, {
    required this.assetOf,
    required this.policy,
  });

  /// The editor.
  final PickerEditor editor;

  /// The asset behind a key of the gallery.
  final LibraryAsset? Function(MediaKey key) assetOf;

  /// How the editor behaves here.
  final EditPolicy policy;

  PickerVideoDesk? _deskOf(GalleryItem item) => switch (editor.desk.value) {
    final desk? when desk.key == item.key && desk.isOpen => desk,
    _ => null,
  };

  @override
  Listenable get changes => editor.shown;

  @override
  bool usesEffects(GalleryItem item) => switch (assetOf(item.key)) {
    final asset? => editor.usesEffects(asset, policy),
    null => false,
  };

  @override
  bool leads(GalleryItem item) => _deskOf(item)?.leads ?? false;

  @override
  bool hasTimeline(GalleryItem item) => switch (assetOf(item.key)) {
    final asset? =>
      editor.hasControls(asset, policy) &&
          editor.toolsFor(asset, policy).contains(EditTool.trim),
    null => false,
  };

  @override
  ViewerVideoHold? holdOf(GalleryItem item) => _deskOf(item)?.hold;

  @override
  Widget? buildPicture(BuildContext context, GalleryItem item) =>
      switch (_deskOf(item)) {
        final desk?
            when desk.isChanged || desk.excerpt != null || desk.still != null =>
          _DeskPicture(desk),
        _ => null,
      };

  @override
  bool back() => editor.desk.value?.back() ?? false;
}
