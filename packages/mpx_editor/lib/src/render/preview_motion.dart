import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/render/host_picture.dart';

/// What plays in a preview: the host's animated pictures, each at the frame of
/// the one time they share.
///
/// It notifies when a picture has another frame, which is all that changes: the
/// preview itself does not notify for it, so nothing is laid out or built.
/// Whoever shows the preview gives it time with [advance] while [needsFrames].
///
/// It rests, and nothing asks for frames, while no animated picture is seen,
/// while [reducesMotion], and while [isHeld]. At rest for one of the last two
/// each shows its first frame, as a still does.
///
/// Over a photo the time runs by itself. Over a video it is the video's, given
/// with [follow]: each picture is at the frame the export has at that moment,
/// and stands when the video does.
final class PreviewMotion extends ChangeNotifier {
  /// Creates the motion; with [isHeld] nothing plays until it is let go.
  PreviewMotion({bool isHeld = false}) : _isHeld = isHeld;

  /// The most frames a second a picture is asked for.
  static const int maxRate = MotionPolicy.rate;

  /// The longest side a frame is asked for. An export makes them no larger.
  static const int maxSide = MotionPolicy.side;

  // The sides asked for: a pinch does not make each frame another size, which
  // a host may keep a buffer for.
  static const List<int> _sides = [64, 128, 256, maxSide];

  final ValueNotifier<bool> _needsFrames = ValueNotifier(false);
  final Map<MovingPicture, double> _seen = {};
  final Map<Object, (MovingPicture picture, double side)> _joined = {};
  bool _isWatching = false;
  bool _isTelling = false;
  bool _isDisposed = false;
  Duration _time = Duration.zero;
  Duration Function()? _clock;
  bool _isStanding = false;

  /// Whether it wants [advance] on every frame.
  ValueListenable<bool> get needsFrames => _needsFrames;

  /// Pixels of the screen to a unit of the canvas the preview is painted on.
  double pixelRatio = 1;

  /// Whether the user asked for less motion.
  bool get reducesMotion => _reducesMotion;
  bool _reducesMotion = false;
  set reducesMotion(bool value) {
    if (value == _reducesMotion) return;
    _reducesMotion = value;
    _changed();
  }

  /// Whether the result will not move, so that the preview must not either.
  bool get isHeld => _isHeld;
  bool _isHeld;
  set isHeld(bool value) {
    if (value == _isHeld) return;
    _isHeld = value;
    _changed();
  }

  bool get _rests => _reducesMotion || _isHeld;

  void _changed() {
    _revision++;
    _tell();
    notifyListeners();
  }

  /// Takes the time from [clock] instead of counting it. While [isStanding]
  /// the clock does not move: every picture goes to its frame at that moment
  /// and no more is asked for. Call it again when the clock moves otherwise
  /// than by itself.
  void follow(Duration Function() clock, {required bool isStanding}) {
    _clock = clock;
    _isStanding = isStanding;
    if (_isStanding) _askAll();
    _tell();
  }

  /// [passed] went by.
  void advance(Duration passed) {
    if (!_needsFrames.value) return;
    if (_clock == null) _time += passed;
    _askAll();
  }

  void _askAll() {
    if (_isDisposed || _rests) return;
    final time = _clock?.call() ?? _time;
    _playing.forEach((picture, side) {
      picture._ask(
        time.isNegative ? Duration.zero : time,
        _sideFor(side * pixelRatio),
      );
    });
  }

  // What is seen, and how large.
  Map<MovingPicture, double> get _playing {
    if (_joined.isEmpty) return _seen;
    final all = {..._seen};
    for (final (picture, side) in _joined.values) {
      all[picture] = math.max(all[picture] ?? 0, side);
    }
    return all;
  }

  bool get _wantsFrames =>
      !_rests && !_isStanding && _playing.keys.any((picture) => picture.moves);

  /// Changes with every change of what the pictures show: what was made from
  /// them is as old as this was.
  int get revision => _revision;
  int _revision = 0;

  /// Goes to [time] and waits until every picture seen in the last [watch] shows
  /// its frame of it: for an export, which must have each one. Fails when one
  /// cannot be had.
  Future<void> seek(Duration time) => Future.wait([
    for (final MapEntry(key: picture, value: side) in _seen.entries)
      picture._seek(time, _sideFor(side * pixelRatio)),
  ]);

  static int _sideFor(double wanted) =>
      _sides.firstWhere((side) => side >= wanted, orElse: () => maxSide);

  /// Runs [paint] and takes what it draws ([imageOf]) for what is seen.
  void watch(VoidCallback paint) {
    _seen.clear();
    _isWatching = true;
    try {
      paint();
    } finally {
      _isWatching = false;
    }
    // Standing, it is not asked again by itself for what has just come.
    if (_wantsFrames != _needsFrames.value || _isStanding) _tell();
  }

  /// Plays [picture] for [viewer], which draws it itself ([shownOf]), [side]
  /// logical pixels large, beside what the preview draws. Until it leaves
  /// ([leave]).
  void join(Object viewer, MovingPicture picture, double side) {
    if (_isDisposed || _joined[viewer] == (picture, side)) return;
    _joined[viewer] = (picture, side);
    _tell();
  }

  /// [viewer] shows nothing any more.
  void leave(Object viewer) {
    if (_joined.remove(viewer) != null) _tell();
  }

  /// What [picture] shows now.
  ui.Image shownOf(MovingPicture picture) =>
      _rests ? picture.first : picture._shown;

  // After the frame's painting: who listens starts a ticker.
  void _tell() {
    if (_isTelling) return;
    _isTelling = true;
    scheduleMicrotask(() {
      _isTelling = false;
      if (_isDisposed) return;
      _needsFrames.value = _wantsFrames;
      if (_isStanding) _askAll();
    });
  }

  /// What [picture] shows now, to be drawn into [box] of [canvas].
  ui.Image imageOf(MovingPicture picture, ui.Canvas canvas, ui.Rect box) {
    if (_isWatching && canvas.getLocalClipBounds().overlaps(box)) {
      final to = canvas.getTransform();
      final scale = math.sqrt(to[0] * to[0] + to[1] * to[1]);
      _seen[picture] = math.max(_seen[picture] ?? 0, box.longestSide * scale);
    }
    return shownOf(picture);
  }

  /// Starts to play [picture], whose frame at zero is [first]; both are its
  /// from now on.
  MovingPicture play(HostPicture$Animated picture, ui.Image first) =>
      MovingPicture._(picture, first, () {
        _revision++;
        if (_isDisposed) return;
        notifyListeners();
        // The one it waited for may be of a moment that is over.
        if (_isStanding) _tell();
      });

  @override
  void dispose() {
    _isDisposed = true;
    _seen.clear();
    _joined.clear();
    _needsFrames.dispose();
    super.dispose();
  }
}

/// One of the host's animated pictures in a preview: the frame it shows and
/// the one it waits for. A frame that comes late is followed by the one of its
/// time, not by those in between.
final class MovingPicture {
  MovingPicture._(this._picture, this.first, this._onChanged);

  final HostPicture$Animated _picture;
  final VoidCallback _onChanged;

  /// The frame at zero.
  final ui.Image first;

  late final FrameLoop? _loop = switch (_picture.duration) {
    > Duration.zero => FrameLoop(
      // The size plays no part here.
      size: MediaDimensions(first.width, first.height),
      period: _picture.duration,
      frameRate: _picture.rateWithin(PreviewMotion.maxRate),
    ),
    _ => null,
  };

  ui.Image? _frame;
  int _index = 0;
  bool _isWaiting = false;
  bool _hasFailed = false;
  bool _isDisposed = false;
  bool _isReleased = false;

  ui.Image get _shown => _frame ?? first;

  /// Whether it has a second frame to show.
  bool get moves => !_hasFailed && (_loop?.length ?? 1) > 1;

  void _ask(Duration time, int side) {
    final loop = _loop;
    if (loop == null || _isWaiting || _hasFailed || _isDisposed) return;
    final index = loop.frameAt(time);
    if (index == _index) return;
    if (index == 0) {
      _show(0, null);
    } else {
      unawaited(_load(index, loop.timeOf(index), side));
    }
  }

  Future<void> _seek(Duration time, int side) async {
    final loop = _loop;
    if (loop == null || !moves) return;
    final index = loop.frameAt(time);
    if (index == _index) return;
    if (index == 0) return _show(0, null);
    _isWaiting = true;
    try {
      final image = await _picture.frameAt(loop.timeOf(index), side);
      if (_isDisposed) return image.dispose();
      _show(index, image);
    } finally {
      _isWaiting = false;
      if (_isDisposed) _release();
    }
  }

  Future<void> _load(int index, Duration time, int side) async {
    _isWaiting = true;
    try {
      final image = await _picture.frameAt(time, side);
      _isWaiting = false;
      if (_isDisposed) return image.dispose();
      _show(index, image);
    } on Object catch (error, stackTrace) {
      _isWaiting = false;
      _hasFailed = true;
      // It goes on standing still. The export asks again, and fails with it.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'mpx_editor',
          context: ErrorDescription('while drawing a frame of host content'),
        ),
      );
      if (!_isDisposed) _onChanged();
    } finally {
      if (_isDisposed) _release();
    }
  }

  void _show(int index, ui.Image? image) {
    _index = index;
    _frame?.dispose();
    _frame = image;
    _onChanged();
  }

  /// Lets go of the picture, once the frame it waits for has come.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    first.dispose();
    _frame?.dispose();
    if (!_isWaiting) _release();
  }

  void _release() {
    if (_isReleased) return;
    _isReleased = true;
    _picture.dispose();
  }
}
