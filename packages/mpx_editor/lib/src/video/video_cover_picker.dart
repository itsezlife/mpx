import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/video/video_seeker.dart';
import 'package:mpx_editor/src/video/video_strip.dart';
import 'package:mpx_editor/src/video/video_track.dart';

/// What a [VideoCoverPicker] is at.
@immutable
final class VideoCoverState {
  /// Creates the state.
  const VideoCoverState({
    required this.time,
    this.isDragging = false,
    this.isPickingImage = false,
  });

  /// The time of the frame that would be the cover.
  final Duration time;

  /// Whether the handle is held.
  final bool isDragging;

  /// Whether the host was asked for a picture and has not answered.
  final bool isPickingImage;

  @override
  bool operator ==(Object other) =>
      other is VideoCoverState &&
      other.time == time &&
      other.isDragging == isDragging &&
      other.isPickingImage == isPickingImage;

  @override
  int get hashCode => Object.hash(time, isDragging, isPickingImage);

  @override
  String toString() =>
      'VideoCoverState($time, isDragging: $isDragging, '
      'isPickingImage: $isPickingImage)';
}

/// The choice of a cover: a strip of its own under one handle, over the part
/// of the video that is kept, or a picture of the host's.
///
/// `VideoEditController.openCover` gives it, and it ends with [confirm],
/// [cancel] or a picked picture; the controller lets it go then, and every
/// call after that does nothing. The surface shows the frame under the
/// handle.
final class VideoCoverPicker implements ValueListenable<VideoCoverState> {
  /// Creates the picker over [surface]; the controller does.
  @internal
  VideoCoverPicker({
    required VideoSurface surface,
    required MediaDimensions videoSize,
    required this.range,
    required Duration time,
    required double playSlop,
    required Duration last,
    required VideoSeeker seeker,
    required void Function(VideoCover? cover) onDone,
  }) : _videoSize = videoSize,
       _playSlop = playSlop,
       _last = last,
       _seeker = seeker,
       _onDone = onDone {
    _reader = VideoStripReader(
      surface.frames,
      () => _strip.value = _reader.strip,
    );
    _state = ValueNotifier(VideoCoverState(time: time));
    _seeker.seek(time);
  }

  /// The time the strip covers.
  final VideoTrim range;

  final MediaDimensions _videoSize;
  final double _playSlop;
  final Duration _last;
  final VideoSeeker _seeker;
  final void Function(VideoCover? cover) _onDone;

  late final ValueNotifier<VideoCoverState> _state;
  late final VideoStripReader _reader;
  final ValueNotifier<VideoStrip?> _strip = ValueNotifier(null);
  VideoTrack? _track;
  int? _pointer;
  double _grip = 0;
  bool _isOver = false;

  @override
  VideoCoverState get value => _state.value;

  /// The frames of the strip; null before [layout].
  ValueListenable<VideoStrip?> get strip => _strip;

  /// Where the handle lies; null before [layout].
  double? get handleX => _track?.xOf(value.time);

  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _state.removeListener(listener);

  /// Gives the place of the strip, or takes it away with null. Call it
  /// outside of a build.
  void layout(Rect? place, {double pixelRatio = 1}) {
    if (_isOver) return;
    if (place == null || place.isEmpty) {
      _track = null;
      return;
    }
    _reader.show(
      _track = VideoTrack(
        rect: place,
        window: range,
        videoSize: _videoSize,
        pixelRatio: pixelRatio,
      ),
    );
  }

  /// A pointer came down at [x]: it takes the handle, or brings it there.
  /// Returns whether it was taken; a second one is not.
  bool pointerDown(int pointer, double x) {
    final track = _track;
    if (_isOver || track == null || _pointer != null || value.isPickingImage) {
      return false;
    }
    final handle = track.xOf(value.time);
    final isOnHandle = (x - handle).abs() <= _playSlop;
    if (!isOnHandle && (x < track.rect.left || x > track.rect.right)) {
      return false;
    }
    _pointer = pointer;
    _grip = isOnHandle ? x - handle : 0;
    _show(isOnHandle ? value.time : track.timeAt(x), isDragging: true);
    return true;
  }

  /// The pointer moved.
  void pointerMove(int pointer, double x) {
    if (_isOver || pointer != _pointer) return;
    _show(_track!.timeAt(x - _grip), isDragging: true);
  }

  /// The pointer left, or was cancelled.
  void pointerUp(int pointer) {
    if (_isOver || pointer != _pointer) return;
    _pointer = null;
    _seeker.flush();
    _show(value.time, isDragging: false);
  }

  /// Moves the handle to [time], for a control that is not dragged.
  void moveTo(Duration time) {
    if (_isOver || _pointer != null || value.isPickingImage) return;
    _show(time, isDragging: false);
  }

  /// Takes the frame under the handle. Nothing while the handle is held or a
  /// picture is asked for.
  void confirm() {
    if (_isOver || _pointer != null || value.isPickingImage) return;
    _onDone(VideoCover.frame(value.time));
  }

  /// Asks the host for a picture with [pick], which gives an asset of the
  /// recipe, or null when the user picked none. The asset's picture is shown
  /// cut to `VideoEditController.coverGeometryOf`.
  ///
  /// Dropped while another request is open. An error of [pick] is passed on,
  /// and the picker stays open.
  Future<void> pickImage(Future<RecipeAssetId?> Function() pick) async {
    if (_isOver || _pointer != null || value.isPickingImage) return;
    _setPickingImage(true);
    final RecipeAssetId? asset;
    try {
      asset = await pick();
    } on Object {
      _setPickingImage(false);
      rethrow;
    }
    if (_isOver) return;
    _setPickingImage(false);
    if (asset != null) _onDone(VideoCover.image(asset));
  }

  /// Leaves the cover as it was.
  void cancel() {
    if (!_isOver) _onDone(null);
  }

  /// Lets the picker go; the controller does.
  @internal
  void close() {
    if (_isOver) return;
    _isOver = true;
    _seeker.stop();
    _strip.value = null;
    _reader.dispose();
  }

  void _setPickingImage(bool isPickingImage) {
    if (_isOver) return;
    _state.value = VideoCoverState(
      time: value.time,
      isPickingImage: isPickingImage,
    );
  }

  void _show(Duration time, {required bool isDragging}) {
    final inside = Duration(
      microseconds: math.max(
        range.start.inMicroseconds,
        math.min(time.inMicroseconds, _last.inMicroseconds),
      ),
    );
    if (inside != value.time) _seeker.seek(inside);
    _state.value = VideoCoverState(time: inside, isDragging: isDragging);
  }
}
