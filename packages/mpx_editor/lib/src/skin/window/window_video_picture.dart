import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/surface/editor_press.dart';
import 'package:mpx_editor/src/video/video.dart';

/// Where the picture of [surface] lies in it, for what a window has over a
/// video.
extension type EditorWindowVideoPlace(EditSurfaceController surface) {
  /// The video under edit; what a window has over a video is there only with
  /// one.
  VideoEditController get video => switch (surface.session.video) {
    final video? => video,
    null => throw StateError('The session edits no video.'),
  };

  Listenable? get _changes => surface.value.mode == EditMode.crop
      ? surface.session.crop.scene
      : surface.canvas?.view;

  /// The picture as it will be sent: the crop's frame, or all that the canvas
  /// shows. Null while there is none.
  Rect? get rect => surface.value.mode == EditMode.crop
      ? surface.session.crop.scene.value?.frame
      : surface.canvas?.view.value?.result;
}

/// Over a video's picture: a paused video has a sign in its middle, and a
/// spinner turns there while the picture in a chosen quality is on its way. In
/// a window a click on the picture plays the video and pauses it
/// (`VideoEditPolicy.clickSlop`); without one the sign itself is a button.
///
/// It lets every other pointer through, so the crop goes on under it.
class EditorWindowVideoPicture extends StatefulWidget {
  /// Lies over the picture of [surface].
  const EditorWindowVideoPicture({
    required this.surface,
    required this.look,
    super.key,
  });

  /// The surface; its session edits a video.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  @override
  State<EditorWindowVideoPicture> createState() =>
      _EditorWindowVideoPictureState();
}

class _EditorWindowVideoPictureState extends State<EditorWindowVideoPicture> {
  // The pointer that may still become a click, and where it came down.
  (int, Offset)? _press;

  VideoEditController get _video => _place.video;
  EditorWindowVideoPlace get _place => EditorWindowVideoPlace(widget.surface);

  void _down(PointerDownEvent event) {
    final isClick =
        _press == null &&
        event.buttons == kPrimaryButton &&
        (_place.rect?.contains(event.localPosition) ?? false);
    _press = isClick ? (event.pointer, event.localPosition) : null;
  }

  void _move(PointerMoveEvent event) {
    final slop = _video.policy.clickSlop;
    if (_press case (final pointer, final from) when pointer == event.pointer) {
      final way = (event.localPosition - from).distance;
      if (slop == null || way >= slop) _press = null;
    }
  }

  void _up(PointerUpEvent event) {
    if (_press case (final pointer, _) when pointer == event.pointer) {
      _press = null;
      _toggle();
    }
  }

  void _toggle() {
    if (widget.surface.value.isResting) _video.togglePlay();
  }

  @override
  Widget build(BuildContext context) {
    final hasClick = _video.policy.clickSlop != null;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: hasClick ? _down : null,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: (_) => _press = null,
      child: ListenableBuilder(
        listenable: Listenable.merge([
          _video,
          _video.surface.state,
          _place._changes,
        ]),
        builder: (context, _) {
          final rect = _place.rect;
          if (rect == null) return const SizedBox.expand();
          final EditorLook(:labels) = widget.look;
          final isPlaying = _video.isPlaying;
          final isReady = _video.surface.state.value is VideoSurfaceState$Ready;
          final sign = switch (_video.value.phase) {
            VideoEditPhase$ChoosingQuality(isWaiting: true) =>
              const MediaStatusControl(status: MediaStatus.spinner()),
            _ when isPlaying || !isReady => null,
            _ => _Badge(look: widget.look),
          };
          final badge = IgnorePointer(child: Center(child: sign));
          return Stack(
            children: [
              Positioned.fromRect(
                rect: rect,
                child: hasClick
                    ? Semantics(
                        button: true,
                        label: isPlaying ? labels.pause : labels.play,
                        onTap: _toggle,
                        child: badge,
                      )
                    : sign is _Badge
                    ? Center(
                        child: EditorPress(
                          label: labels.play,
                          onPressed: _toggle,
                          child: sign,
                        ),
                      )
                    : badge,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.look});

  final EditorLook look;

  @override
  Widget build(BuildContext context) {
    final video = look.tokens.window.video;
    // A picture smaller than the badge has a smaller one.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox.square(
        dimension: video.badge,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: video.badgeFill,
            shape: BoxShape.circle,
          ),
          child: Center(
            child: EditorGlyphView(
              look.glyphs.play,
              color: video.badgeColor,
              size: video.badgeGlyph,
            ),
          ),
        ),
      ),
    );
  }
}
