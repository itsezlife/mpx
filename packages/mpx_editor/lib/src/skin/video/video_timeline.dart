import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/skin/editor_labels.dart';
import 'package:mpx_editor/src/skin/video/video_track_view.dart';
import 'package:mpx_editor/src/video/video.dart';

/// The timeline: what is kept of the video between two handles, and the one
/// that plays.
@immutable
final class EditorVideoTimeline implements EditorVideoTrackSource {
  /// The timeline of [video].
  const EditorVideoTimeline(
    this.video,
    this.labels, {
    this.keepsPlayhead = false,
  });

  /// The engine.
  final VideoEditController video;

  /// The names of the handles.
  final EditorLabels labels;

  /// `EditorVideoTokens.keepsPlayhead`.
  final bool keepsPlayhead;

  @override
  Listenable get changes => Listenable.merge([
    video,
    video.held,
    video.surface.state,
    video.surface.standingAt,
  ]);

  @override
  ValueListenable<VideoStrip?> get strip => video.strip;

  @override
  bool get hasHandles => video.value.canTrim;

  @override
  (double, double)? get kept {
    final VideoTrim(:start, :end) = video.value.range;
    return switch ((video.xOf(start), video.xOf(end))) {
      (final start?, final end?) when hasHandles => (start, end),
      _ => null,
    };
  }

  // What is held shows the frame it begins or ends with; a play handle that
  // follows that frame would lie over it.
  @override
  double? get playhead => switch (video.value.phase) {
    VideoEditPhase$Dragging(:final handle) when handle != VideoHandle.play =>
      keepsPlayhead ? video.xOf(video.stoodAt) : null,
    _ => video.xOf(video.playhead),
  };

  @override
  bool get isPlaying => switch (video.value.phase) {
    VideoEditPhase$Dragging() => false,
    _ => video.surface.state.value.playing,
  };

  @override
  List<EditorTrackHandle> get handles {
    final VideoTrim(:start, :end) = video.value.range;
    return [
      if (hasHandles) _handle(VideoHandle.start, labels.trimStart, start),
      _handle(VideoHandle.play, labels.position, video.playhead),
      if (hasHandles) _handle(VideoHandle.end, labels.trimEnd, end),
    ];
  }

  EditorTrackHandle _handle(VideoHandle handle, String label, Duration time) {
    final duration = video.source.duration;
    Duration after(int direction) {
      final to = time + duration * (direction / 20);
      if (to < Duration.zero) return Duration.zero;
      return to > duration ? duration : to;
    }

    return EditorTrackHandle(
      label: label,
      value: EditorLabels.timeOf(time),
      valueAfter: (direction) => EditorLabels.timeOf(after(direction)),
      x: video.xOf(time),
      onStep: (direction) => video.moveHandle(handle, after(direction)),
    );
  }

  @override
  void layout(Rect? place, {required double pixelRatio}) =>
      video.layout(place, pixelRatio: pixelRatio);

  @override
  bool pointerDown(int pointer, double x) => video.pointerDown(pointer, x);

  @override
  void pointerMove(int pointer, double x) => video.pointerMove(pointer, x);

  @override
  void pointerUp(int pointer) => video.pointerUp(pointer);

  @override
  bool operator ==(Object other) =>
      other is EditorVideoTimeline &&
      identical(other.video, video) &&
      other.keepsPlayhead == keepsPlayhead;

  @override
  int get hashCode => Object.hash(identityHashCode(video), keepsPlayhead);
}
