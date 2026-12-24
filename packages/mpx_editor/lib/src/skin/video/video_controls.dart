import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';
import 'package:mpx_editor/src/skin/editor_labels.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/video/video_quality_sign.dart';
import 'package:mpx_editor/src/skin/video/video_quality_steps.dart';
import 'package:mpx_editor/src/skin/video/video_track_view.dart';
import 'package:mpx_editor/src/surface/surface.dart';
import 'package:mpx_editor/src/video/video.dart';

/// A video's quick controls: the sound, the cover and the quality over the
/// timeline. The quality steps and the choice of a cover come in its place, so
/// the height is always the same ([EditorVideoControls.extentOf]).
class EditorVideoControls extends StatefulWidget {
  /// The controls of [controls].
  const EditorVideoControls({
    required this.controls,
    required this.look,
    super.key,
  });

  /// The height of the controls.
  static double extentOf(EditorLook look) => look.tokens.video.extent;

  /// What there is.
  final EditVideoControls controls;

  /// The look.
  final EditorLook look;

  @override
  State<EditorVideoControls> createState() => _EditorVideoControlsState();
}

enum _Stage { timeline, quality, cover }

class _EditorVideoControlsState extends State<EditorVideoControls>
    with SingleTickerProviderStateMixin {
  // How much of the stage that is seen is there. The next one comes only once
  // it is gone.
  late final AnimationController _there = AnimationController(
    vsync: this,
    value: 1,
  )..addStatusListener(_onStatus);
  late _Stage _seen = _wanted;
  // Kept while its stage goes.
  VideoCoverPicker? _picker;

  VideoEditController get _video => widget.controls.video;

  _Stage get _wanted => switch (_video.value.phase) {
    VideoEditPhase$ChoosingQuality() => _Stage.quality,
    VideoEditPhase$PickingCover() => _Stage.cover,
    VideoEditPhase$Idle() || VideoEditPhase$Dragging() => _Stage.timeline,
  };

  @override
  void initState() {
    super.initState();
    _picker = _video.coverPicker;
    _video.addListener(_follow);
  }

  @override
  void didUpdateWidget(EditorVideoControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.controls.video;
    if (identical(old, _video)) return;
    old.removeListener(_follow);
    _video.addListener(_follow);
    _picker = _video.coverPicker;
    _seen = _wanted;
    _there.value = 1;
  }

  @override
  void dispose() {
    _video.removeListener(_follow);
    _there.dispose();
    super.dispose();
  }

  void _follow() {
    _picker = _video.coverPicker ?? _picker;
    if (_wanted == _seen) {
      if (_there.status == AnimationStatus.reverse) _come();
      return;
    }
    if (_there.status == AnimationStatus.reverse) return;
    final length = _length;
    if (length == Duration.zero) return _change();
    unawaited(_there.animateBack(0, duration: length, curve: Curves.easeIn));
  }

  Duration get _length => MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : widget.look.motion.videoStage;

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) _change();
  }

  void _change() {
    setState(() => _seen = _wanted);
    _come();
  }

  void _come() {
    final length = _length;
    if (length == Duration.zero) {
      _there.value = 1;
    } else {
      unawaited(_there.animateTo(1, duration: length, curve: Curves.easeOut));
    }
  }

  @override
  Widget build(BuildContext context) {
    final EditorVideoControls(:look, :controls) = widget;
    return SizedBox(
      height: EditorVideoControls.extentOf(look),
      child: ClipRect(
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: AnimatedBuilder(
            animation: _there,
            builder: (context, child) => IgnorePointer(
              ignoring: _there.value < 1,
              child: Opacity(
                opacity: _there.value,
                child: Transform.translate(
                  offset: Offset(0, 24 * (1 - _there.value)),
                  child: child,
                ),
              ),
            ),
            child: ListenableBuilder(
              listenable: _video,
              builder: (context, _) => switch ((_seen, _picker)) {
                (_Stage.quality, _) => _QualityStage(video: _video, look: look),
                (_Stage.cover, final picker?) => _CoverStage(
                  key: ObjectKey(picker),
                  picker: picker,
                  pick: controls.pickCover,
                  look: look,
                ),
                _ => _TimelineStage(controls: controls, look: look),
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The row of buttons, and under it what a stage has.
class _Rows extends StatelessWidget {
  const _Rows({required this.look, required this.row, required this.child});

  final EditorLook look;
  final Widget row;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(
        height: look.tokens.video.row,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: look.tokens.video.side - 4),
          child: row,
        ),
      ),
      Expanded(child: child ?? const SizedBox.shrink()),
    ],
  );
}

class _TimelineStage extends StatelessWidget {
  const _TimelineStage({required this.controls, required this.look});

  final EditVideoControls controls;
  final EditorLook look;

  void _toggleMute() {
    final EditVideoControls(:video, :onNotice) = controls;
    final before = video.value.isMuted;
    video.toggleMute();
    final after = video.value.isMuted;
    if (after == before) return;
    onNotice(EditNotice$Text(after ? look.labels.muted : look.labels.unmuted));
  }

  void _openQuality() {
    final EditVideoControls(:video, :onNotice) = controls;
    if (!video.openQuality() &&
        video.value.quality.access == VideoQualityAccess.lowSource) {
      onNotice(EditNotice$Text(look.labels.qualityFixed));
    }
  }

  @override
  Widget build(BuildContext context) {
    final EditVideoControls(:video, :tools) = controls;
    final EditorLook(:tokens, :labels, :glyphs) = look;
    final VideoEditState(:quality, :output, :isMuted) = video.value;
    return _Rows(
      look: look,
      row: NavigationToolbar(
        middleSpacing: 4,
        leading: tools.contains(EditTool.mute) && video.value.canMute
            ? _PlateButton(
                look: look,
                label: labels.mute,
                isOn: isMuted,
                onPressed: _toggleMute,
                child: EditorGlyphView(
                  isMuted ? glyphs.mute : glyphs.sound,
                  size: 20,
                  color: tokens.foreground,
                ),
              )
            : null,
        middle: tools.contains(EditTool.cover) && video.value.canCover
            ? _CoverButton(video: video, look: look)
            : null,
        trailing: tools.contains(EditTool.quality)
            ? Opacity(
                opacity: quality.access == VideoQualityAccess.muted ? 0.5 : 1,
                child: _PlateButton(
                  look: look,
                  label: labels.quality,
                  onPressed: quality.access == VideoQualityAccess.muted
                      ? null
                      : _openQuality,
                  width: 44,
                  child: EditorVideoQualitySign(
                    size: output.compression.size,
                    look: look,
                  ),
                ),
              )
            : null,
      ),
      child: tools.contains(EditTool.trim)
          ? EditorVideoTrackView(
              source: _TimelineSource(video, labels),
              look: look,
            )
          : null,
    );
  }
}

/// The chosen cover, small, and what it is.
class _CoverButton extends StatelessWidget {
  const _CoverButton({required this.video, required this.look});

  final VideoEditController video;
  final EditorLook look;

  @override
  Widget build(BuildContext context) => _WordButton(
    look: look,
    label: look.labels.cover,
    onPressed: video.openCover,
    leading: ValueListenableBuilder(
      valueListenable: video.still,
      builder: (context, still, _) => still == null
          ? EditorGlyphView(
              look.glyphs.cover,
              size: 18,
              color: look.tokens.foreground,
            )
          : ClipOval(
              child: RawImage(
                image: still.image,
                width: 20,
                height: 20,
                fit: BoxFit.cover,
              ),
            ),
    ),
  );
}

class _QualityStage extends StatelessWidget {
  const _QualityStage({required this.video, required this.look});

  final VideoEditController video;
  final EditorLook look;

  @override
  Widget build(BuildContext context) => _Rows(
    look: look,
    row: _Ends(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: EditorWord(
            look.labels.describeVideo(video.value.output),
            style: look.tokens.small.copyWith(color: look.tokens.foreground),
          ),
        ),
        _WordButton(
          look: look,
          label: look.labels.done,
          isMain: true,
          onPressed: video.closeQuality,
        ),
      ],
    ),
    child: EditorVideoQualitySteps(video: video, look: look),
  );
}

class _CoverStage extends StatelessWidget {
  const _CoverStage({
    required this.picker,
    required this.pick,
    required this.look,
    super.key,
  });

  final VideoCoverPicker picker;
  final Future<RecipeAssetId?> Function(BuildContext context)? pick;
  final EditorLook look;

  Future<void> _pick(BuildContext context) async {
    try {
      await picker.pickImage(() => pick!(context));
    } on Object catch (error, stackTrace) {
      // The choice stays open; the host told its user, or nothing was to say.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'mpx_editor',
          context: ErrorDescription('while the host was asked for a cover'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final EditorLook(:labels) = look;
    return _Rows(
      look: look,
      row: _Ends(
        children: [
          _WordButton(
            look: look,
            label: labels.cancel,
            onPressed: picker.cancel,
          ),
          if (pick != null)
            _WordButton(
              look: look,
              label: labels.coverFromPhotos,
              onPressed: () => unawaited(_pick(context)),
            ),
          _WordButton(
            look: look,
            label: labels.setCover,
            isMain: true,
            onPressed: picker.confirm,
          ),
        ],
      ),
      child: EditorVideoTrackView(
        source: _CoverSource(picker, labels),
        look: look,
      ),
    );
  }
}

/// What a row has at its ends and between them, all smaller together where
/// there is no room.
class _Ends extends StatelessWidget {
  const _Ends({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => FittedBox(
      fit: BoxFit.scaleDown,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: constraints.maxWidth),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: children,
        ),
      ),
    ),
  );
}

/// A sign on a plate of its own over the picture.
class _PlateButton extends StatelessWidget {
  const _PlateButton({
    required this.look,
    required this.label,
    required this.onPressed,
    required this.child,
    this.isOn,
    this.width,
  });

  final EditorLook look;
  final String label;
  final bool? isOn;
  final VoidCallback? onPressed;
  final double? width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens) = look;
    final height = tokens.video.button;
    // The plate is smaller than what a finger hits.
    return EditorPress(
      label: label,
      isSelected: isOn,
      onPressed: onPressed,
      radius: 20,
      child: SizedBox(
        width: (width ?? height) + 8,
        height: tokens.video.row,
        child: Center(
          child: SizedBox(
            width: width ?? height,
            height: height,
            child: EditorPill(
              tokens: tokens,
              fill: tokens.video.fill,
              child: Center(child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// A word on a plate, which gets smaller where there is no room for it.
class _WordButton extends StatelessWidget {
  const _WordButton({
    required this.look,
    required this.label,
    required this.onPressed,
    this.leading,
    this.isMain = false,
  });

  final EditorLook look;
  final String label;
  final Widget? leading;
  final bool isMain;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens) = look;
    return EditorPress(
      label: label,
      onPressed: onPressed,
      radius: 40,
      child: Container(
        height: tokens.video.row,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Center(
          widthFactor: 1,
          child: SizedBox(
            height: tokens.video.pill,
            child: EditorPill(
              tokens: tokens,
              fill: isMain ? tokens.accent : tokens.video.fill,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (leading case final leading?) ...[
                      leading,
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: EditorWord(
                        label,
                        style: tokens.barButton.copyWith(
                          color: isMain ? tokens.onAccent : tokens.foreground,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The timeline: what is kept of the video between two handles, and the one
/// that plays.
@immutable
final class _TimelineSource implements EditorVideoTrackSource {
  const _TimelineSource(this.video, this.labels);

  final VideoEditController video;
  final EditorLabels labels;

  @override
  Listenable get changes =>
      Listenable.merge([video, video.surface.state, video.surface.standingAt]);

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

  // A trim handle that is held shows the frame under it; the play handle
  // would lie over it.
  @override
  double? get playhead => switch (video.value.phase) {
    VideoEditPhase$Dragging(handle: VideoHandle.start || VideoHandle.end) =>
      null,
    _ => video.xOf(video.playhead),
  };

  @override
  bool get isPlaying =>
      video.value.phase is! VideoEditPhase$Dragging &&
      video.surface.state.value.playing;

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
      other is _TimelineSource && identical(other.video, video);

  @override
  int get hashCode => identityHashCode(video);
}

/// The strip a cover is chosen on, with one handle.
@immutable
final class _CoverSource implements EditorVideoTrackSource {
  const _CoverSource(this.picker, this.labels);

  final VideoCoverPicker picker;
  final EditorLabels labels;

  @override
  Listenable get changes => picker;

  @override
  ValueListenable<VideoStrip?> get strip => picker.strip;

  @override
  bool get hasHandles => false;

  @override
  (double, double)? get kept => null;

  @override
  double? get playhead => picker.handleX;

  @override
  bool get isPlaying => false;

  @override
  List<EditorTrackHandle> get handles {
    final time = picker.value.time;
    Duration after(int direction) =>
        time + picker.range.duration * (direction / 20);
    return [
      EditorTrackHandle(
        label: labels.position,
        value: EditorLabels.timeOf(time),
        valueAfter: (direction) {
          final VideoTrim(:start, :end) = picker.range;
          final to = after(direction);
          return EditorLabels.timeOf(
            to < start ? start : (to > end ? end : to),
          );
        },
        x: picker.handleX,
        onStep: (direction) => picker.moveTo(after(direction)),
      ),
    ];
  }

  @override
  void layout(Rect? place, {required double pixelRatio}) =>
      picker.layout(place, pixelRatio: pixelRatio);

  @override
  bool pointerDown(int pointer, double x) => picker.pointerDown(pointer, x);

  @override
  void pointerMove(int pointer, double x) => picker.pointerMove(pointer, x);

  @override
  void pointerUp(int pointer) => picker.pointerUp(pointer);

  @override
  bool operator ==(Object other) =>
      other is _CoverSource && identical(other.picker, picker);

  @override
  int get hashCode => identityHashCode(picker);
}
