import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/paint/paint.dart';
import 'package:mpx_editor/src/render/edit_frame.dart';
import 'package:mpx_editor/src/render/edit_picture.dart';
import 'package:mpx_editor/src/render/edit_source.dart';
import 'package:mpx_editor/src/render/host_pictures.dart';
import 'package:mpx_editor/src/render/preview_motion.dart';
import 'package:mpx_editor/src/render/render_content.dart';

/// The picture an editor shows while a recipe changes: the item with every
/// edit drawn on it.
///
/// It draws with the steps the still is made with, so what is seen is what is
/// exported. Set [recipe] for each change, a slider's every move too, and
/// draw when it notifies; nothing is skipped and nothing waits.
///
/// Host content that moves plays in it: draw when [motion] notifies too. Over a
/// video it is where the export has it at that moment of the video.
sealed class EditPreview extends ChangeNotifier {
  EditPreview._(this._recipe, {required bool plays, bool playsCutout = false})
    : _plays = plays,
      _playsCutout = playsCutout,
      motion = PreviewMotion(isHeld: !plays);

  /// Shows [recipe] over the video on [surface], which stays its maker's; see
  /// [EditPreview$Video] and, for [plays], [load]. [rest] is `VideoEditPolicy.frameRest`.
  factory EditPreview.video(
    VideoSurface surface, {
    required EditRecipe recipe,
    required int maxSide,
    RenderContent content,
    PaintRaster? paintRaster,
    bool plays,
    Duration rest,
  }) = EditPreview$Video._;

  /// Reads [source] at no more than [maxSide] pixels on its longer side, and
  /// shows [recipe], or the source as it is without one.
  ///
  /// [maxSide] is the longer side of the place it is shown in, in physical
  /// pixels. [paintRaster] says how finished strokes are kept; the platform's
  /// when null. Without [plays] nothing moves, for an item whose result will
  /// not; without [playsCutout] nothing does under a cutout. Fails with an
  /// `EditRenderFailed` when the source cannot be read.
  static Future<EditPreview$Photo> load(
    EditSource source, {
    required int maxSide,
    EditRecipe? recipe,
    RenderContent content = const RenderContent(),
    PaintRaster? paintRaster,
    bool plays = true,
    bool playsCutout = false,
  }) async {
    final loaded = await source.load(
      (size) => size.within(math.max(1, maxSide)),
    );
    return EditPreview$Photo._(
      LoadedSource(
        image: loaded.image,
        size: recipe?.source.size ?? loaded.size,
      ),
      recipe: recipe,
      content: content,
      paintRaster: paintRaster,
      plays: plays,
      playsCutout: playsCutout,
    );
  }

  final bool _plays;
  final bool _playsCutout;

  /// What moves in it, and the time it gets.
  final PreviewMotion motion;

  /// The upright size of the original: what a new recipe is made for.
  MediaDimensions get sourceSize => _recipe.source.size;

  /// The recipe it shows.
  EditRecipe get recipe => _recipe;
  EditRecipe _recipe;
  set recipe(EditRecipe recipe) {
    if (recipe == _recipe) return;
    _recipe = recipe;
    _show(recipe);
    notifyListeners();
  }

  /// Where the picture lies in the result.
  EditFrame get frame => EditFrame(sourceSize, _recipe.geometry);

  /// Whether it shows all of [recipe], or for how much it still loads
  /// something: a shader the first time, a host's picture, a video's frame.
  bool get isSettled;

  /// Why an edit of [recipe] does not show, or null. The rest is drawn; the
  /// still would fail with this.
  Object? get failure;

  /// The host's pictures it shows, for a field that lies over it.
  HostPictures get pictures;

  /// Draws the result into a rectangle of [size] at the origin, cut to [clip]
  /// when the output will be. Keep the shape of [frame].
  void paint(ui.Canvas canvas, ui.Size size, {OutputClip? clip});

  /// Draws the whole picture before the crop, in source space: for a view
  /// that shows what the crop leaves out and places the picture itself.
  void paintSource(ui.Canvas canvas);

  void _show(EditRecipe recipe);

  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }
}

/// A photo's preview: the source, reduced to the screen, with every edit.
final class EditPreview$Photo extends EditPreview {
  EditPreview$Photo._(
    LoadedSource source, {
    required EditRecipe? recipe,
    required RenderContent content,
    required PaintRaster? paintRaster,
    required super.plays,
    required super.playsCutout,
  }) : super._(recipe ?? EditRecipe(source: RecipeSource(source.size))) {
    _picture = EditPicture(
      source,
      content: content,
      paintRaster: paintRaster,
      motion: motion,
      onChanged: notifyListeners,
    );
    _show(_recipe);
  }

  late final EditPicture _picture;

  /// The untouched source, at the size it was read in.
  Future<PixelImage> readSource() => _picture.readSource();

  /// How much is seen of what the cutout takes away, 0 to 1: while the user
  /// brings some of it back. A still never shows it.
  double get ghost => _picture.scope.ghost;
  set ghost(double ghost) {
    if (ghost == _picture.scope.ghost) return;
    _picture.scope.ghost = ghost;
    notifyListeners();
  }

  @override
  HostPictures get pictures => _picture.scope.hostPictures;

  @override
  bool get isSettled => _picture.isSettled;

  @override
  Object? get failure => _picture.failure;

  @override
  void _show(EditRecipe recipe) {
    motion.isHeld = !_plays || (recipe.cutout != null && !_playsCutout);
    _picture.show(recipe);
  }

  @override
  void paint(ui.Canvas canvas, ui.Size size, {OutputClip? clip}) =>
      motion.watch(() => _picture.paintResult(canvas, size, clip: clip));

  @override
  void paintSource(ui.Canvas canvas) =>
      motion.watch(() => _picture.paintSource(canvas));

  @override
  void dispose() {
    _picture.dispose();
    super.dispose();
  }
}

/// A video's preview: what Flutter draws over the moving picture of its
/// [surface]. `EditCanvas` puts the two on top of each other; neither is the
/// video under edit alone.
///
/// Paint and entities are always drawn here. The colours are drawn by the
/// player's effect chain while the video moves. When it stands still the
/// untouched frame is read and drawn with the steps a photo is drawn with, so
/// a slider answers at once, which no chain does for a paused picture.
///
/// **The frame read covers the surface exactly while the surface stands on the
/// same frame** (`VideoSurface.standingAt`): it appears over an equal picture,
/// stays after a play or a seek until the surface has another frame, and goes
/// with that one. There is no moment at which the time could step back or the
/// colours of an older value could show.
///
/// A video whose colours were never changed is the surface alone: nothing is
/// drawn twice, and nothing can differ. The frame is read all the same, to be
/// there for the first move of a slider: the first one at once, one that comes
/// after a seek or a pause once the surface has stood on it for a rest.
final class EditPreview$Video extends EditPreview {
  EditPreview$Video._(
    this.surface, {
    required EditRecipe recipe,
    required this.maxSide,
    RenderContent content = const RenderContent(),
    PaintRaster? paintRaster,
    super.plays = true,
    Duration rest = const Duration(milliseconds: 400),
  }) : _rest = rest,
       super._(recipe) {
    _over = EditPicture(
      LoadedSource(image: _nothing(), size: sourceSize),
      pixels: sourceSize.within(math.max(1, maxSide)),
      content: content,
      paintRaster: paintRaster,
      motion: motion,
      onChanged: notifyListeners,
    );
    _found = surface.effects?.adjust.value;
    _hasColours = _found != null;
    _show(recipe);
    surface.standingAt.addListener(_follow);
    _follow();
  }

  /// The video, moving. Its picture lies under what this draws.
  final VideoSurface surface;

  /// The longest side its frames are read at, in pixels.
  final int maxSide;

  // The paint and the entities, over nothing: the same pictures whoever draws
  // the video below, so a stroke is not made again at a pause.
  late final EditPicture _over;

  // What the chain drew before, given back at the end.
  late final AdjustPart? _found;
  // Whether the surface's frames may have been drawn with other colours than
  // their own. From then on only a frame read is known to be right.
  late bool _hasColours;

  // The frame that covers, or will once its shader is there.
  _StandingFrame? _frame;
  _FrameRequest? _request;
  Object? _readFailure;

  // A frame nothing needs yet waits for this.
  final Duration _rest;
  Timer? _resting;
  bool _hasStood = false;

  static ui.Image _nothing() {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(1, 1);
    picture.dispose();
    return image;
  }

  // --- The colours -------------------------------------------------------------

  @override
  void _show(EditRecipe recipe) {
    final chain = surface.effects;
    if (chain != null) {
      chain.setAdjust(recipe.adjust);
      if (chain.adjust.value != null && !_hasColours) {
        _hasColours = true;
        _readStanding();
      }
      _frame?.picture.show(_coloured);
    }
    _over.show(recipe.withAdjust(null).withCutout(null));
    _followTime();
  }

  // What the export goes by: a loop begins at the trimmed start. The time of a
  // frame that stands is known exactly, that of a moving one is the playhead's.
  void _followTime() => motion.follow(
    () =>
        (surface.standingAt.value ?? surface.position) -
        (_recipe.video?.trim?.start ?? Duration.zero),
    isStanding: surface.standingAt.value != null,
  );

  // The colours as the chain has them, what it leaves out left out here too,
  // and nothing of what lies over them.
  EditRecipe get _coloured =>
      EditRecipe(source: _recipe.source, adjust: surface.effects?.adjust.value);

  // --- The frame ---------------------------------------------------------------

  // The surface stands on a frame, on another one, or moves.
  void _follow() {
    final at = surface.standingAt.value;
    _followTime();
    if (surface.effects == null) return;
    if (at != _request?.at) {
      _request?.token.cancel();
      _request = null;
    }
    if (at != _frame?.at) _dropFrame();
    _readFailure = null;
    _resting?.cancel();
    if (at != null && _frame == null && _request == null) {
      if (_hasColours || !_hasStood) {
        _readStanding();
      } else {
        _resting = Timer(_rest, _readStanding);
      }
      _hasStood = true;
    }
    notifyListeners();
  }

  void _readStanding() {
    _resting?.cancel();
    final at = surface.standingAt.value;
    if (at == null || _frame != null || _request != null) return;
    unawaited(_read(_request = _FrameRequest(at)));
  }

  Future<void> _read(_FrameRequest request) async {
    VideoFrame? frame;
    Object? failure;
    try {
      frame = await surface.frames.frameAt(
        request.at,
        maxSide: maxSide,
        cancellation: request.token,
      );
    } on Object catch (error) {
      failure = error;
    }
    if (!identical(request, _request)) return frame?.dispose();
    _request = null;
    _readFailure = failure;
    if (frame != null) {
      _frame = _StandingFrame(
        at: request.at,
        picture: EditPicture(
          LoadedSource(image: frame.image, size: sourceSize),
          // As a texture is drawn, or a pause would sharpen or soften it.
          sampling: ui.FilterQuality.low,
          onChanged: notifyListeners,
        )..show(_coloured),
      );
    }
    notifyListeners();
  }

  void _dropFrame() {
    _frame?.picture.dispose();
    _frame = null;
  }

  // Null while the surface is what is to be seen.
  EditPicture? get _cover {
    final frame = _frame;
    if (!_hasColours || frame == null) return null;
    return frame.isReady ? frame.picture : null;
  }

  /// Whether the video is drawn here now, from the frame read, and not by the
  /// [surface].
  bool get covers => _cover != null;

  // --- The picture -------------------------------------------------------------

  @override
  HostPictures get pictures => _over.scope.hostPictures;

  @override
  bool get isSettled =>
      _over.isSettled &&
      (!_hasColours || _request == null && (_frame?.picture.isSettled ?? true));

  @override
  Object? get failure =>
      _over.failure ??
      (_hasColours ? _readFailure ?? _frame?.picture.failure : null);

  /// Draws what lies over the [surface]'s picture; nothing where that shows
  /// through.
  @override
  void paint(ui.Canvas canvas, ui.Size size, {OutputClip? clip}) {
    _cover?.paintResult(canvas, size, clip: clip);
    motion.watch(() => _over.paintResult(canvas, size, clip: clip));
  }

  /// As [paint], before the crop.
  @override
  void paintSource(ui.Canvas canvas) {
    _cover?.paintSource(canvas);
    motion.watch(() => _over.paintSource(canvas));
  }

  @override
  void dispose() {
    surface.standingAt.removeListener(_follow);
    _resting?.cancel();
    _request?.token.cancel();
    _request = null;
    surface.effects?.setAdjust(_found);
    _dropFrame();
    _over.dispose();
    super.dispose();
  }
}

/// The frame a surface stands on, read and drawn with the photo steps.
final class _StandingFrame {
  _StandingFrame({required this.at, required this.picture});

  final Duration at;
  final EditPicture picture;

  // Until its shader is loaded, the first time in an app, it would cover the
  // surface without the colours. Ready once, it stays so.
  bool _wasReady = false;
  bool get isReady => _wasReady = _wasReady || picture.isSettled;
}

final class _FrameRequest {
  _FrameRequest(this.at);

  final Duration at;
  final CancellationToken token = CancellationToken();
}
