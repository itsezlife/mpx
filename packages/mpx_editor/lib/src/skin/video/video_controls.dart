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
import 'package:mpx_editor/src/skin/editor_switch.dart';
import 'package:mpx_editor/src/skin/video/video_quality_sign.dart';
import 'package:mpx_editor/src/skin/video/video_quality_steps.dart';
import 'package:mpx_editor/src/skin/video/video_timeline.dart';
import 'package:mpx_editor/src/skin/video/video_track_view.dart';
import 'package:mpx_editor/src/surface/surface.dart';
import 'package:mpx_editor/src/video/video.dart';

/// A video's quick controls: the sound, the cover and the quality over the
/// timeline. The quality steps and the choice of a cover come in its place, so
/// the height is always the same ([EditorVideoControls.extentOf]).
class EditorVideoControls extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final video = controls.video;
    return SizedBox(
      height: extentOf(look),
      child: ClipRect(
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: ListenableBuilder(
            listenable: video,
            builder: (context, _) {
              final (stage, child) = switch ((
                video.value.phase,
                video.coverPicker,
              )) {
                (VideoEditPhase$ChoosingQuality(), _) => (
                  _Stage.quality,
                  _QualityStage(video: video, look: look),
                ),
                (VideoEditPhase$PickingCover(), final picker?) => (
                  _Stage.cover,
                  _CoverStage(
                    key: ObjectKey(picker),
                    picker: picker,
                    pick: controls.pickCover,
                    look: look,
                  ),
                ),
                _ => (
                  _Stage.timeline,
                  _TimelineStage(controls: controls, look: look),
                ),
              };
              return EditorSwitch(
                // Of another video there is nothing to go.
                key: ObjectKey(video),
                id: stage,
                motion: look.motion.videoStage,
                child: child,
              );
            },
          ),
        ),
      ),
    );
  }
}

enum _Stage { timeline, quality, cover }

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
                  isOn: isMuted,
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
              source: EditorVideoTimeline(video, labels),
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
      EditOp.hostFailed.report(error, stackTrace, what: 'cover');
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
      shape: const EditorPressShape.circle(20),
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
      shape: const EditorPressShape.circle(40),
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
