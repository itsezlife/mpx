import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart' show VideoSurface;
import 'package:mpx_editor/src/color/color.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/edit_input_class_scope.dart';
import 'package:mpx_editor/src/shell/edit_opening.dart';
import 'package:mpx_editor/src/shell/edit_policy.dart';
import 'package:mpx_editor/src/shell/edit_policy_scope.dart';
import 'package:mpx_editor/src/shell/edit_popups.dart';
import 'package:mpx_editor/src/shell/edit_shortcut.dart';
import 'package:mpx_editor/src/shell/edit_skin.dart';
import 'package:mpx_editor/src/shell/edit_surface_controller.dart';
import 'package:mpx_editor/src/shell/edit_surface_layout.dart';
import 'package:mpx_editor/src/shell/edit_surface_state.dart';
import 'package:mpx_editor/src/shell/edit_switch_timing.dart';
import 'package:mpx_editor/src/surface/surface.dart';
import 'package:mpx_editor/src/text/text.dart';
import 'package:mpx_editor/src/video/video.dart';

/// The whole editor over [controller]: the picture, the tools, the host's
/// bars, the notices and the prompts, in the look of [skin].
///
/// Mount it where the picture was, as large as the screen, or push it in a
/// route (`MediaEditor.open` does). It never pops a route: what to do when the
/// edit is over is up to who waits for [EditSurfaceController.ended]. Send the
/// system's back to [EditSurfaceController.back].
///
/// Nothing of it lies on another host's overlay, and none of its texts depends
/// on a `Scaffold` or a `Material` around it. Mounting it closes the keyboard;
/// taking it away opens none.
class EditSurface extends StatefulWidget {
  /// Shows [controller] in the look of [skin].
  const EditSurface({
    required this.controller,
    required this.skin,
    this.policy,
    this.padding,
    this.background,
    this.toolRow,
    this.coverDelay = Duration.zero,
    this.qualityPreview,
    super.key,
  });

  /// The surface. The host's to make and to dispose.
  final EditSurfaceController controller;

  /// The look.
  final EditSkin skin;

  /// Changes the live preset of the environment, after an [EditPolicyScope]
  /// around the surface.
  final EditPolicy Function(EditPolicy preset)? policy;

  /// Kept free around the picture outside of the tools: where the picture lay
  /// in what the surface takes the place of, so that it does not jump. The
  /// bars lie over the picture there. Null leaves it to the skin's layout.
  final EdgeInsets? padding;

  /// Behind the picture in place of the skin's, where the surface takes the
  /// place of a page with a colour of its own.
  final Color? background;

  /// In place of the skin's row of tools, for a page that has its own; it goes
  /// and comes with the bars, and the skin's ends are left out with it. Where
  /// the tools stay beside an open one they are the skin's there.
  final Widget? toolRow;

  /// How long finishing takes before the skin's cover shows that. The surface
  /// takes no touch from the first moment.
  final Duration coverDelay;

  /// Shows a video in the quality the user chose in place of its picture; null
  /// shows none. The same one for as long as the surface is there.
  final ValueListenable<QualityPreviewPhase>? qualityPreview;

  @override
  State<EditSurface> createState() => _EditSurfaceState();
}

class _EditSurfaceState extends State<EditSurface> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  @override
  Widget build(BuildContext context) => EditInputClassScope(
    child: EditorTextRoot.wrap(
      context,
      Material(
        type: MaterialType.transparency,
        child: EditorPressScope(
          tokens: widget.skin.press,
          child: _Surface(
            surface: widget.controller,
            skin: widget.skin,
            policy: widget.policy,
            padding: widget.padding,
            background: widget.background,
            toolRow: widget.toolRow,
            coverDelay: widget.coverDelay,
            qualityPreview: widget.qualityPreview,
          ),
        ),
      ),
    ),
  );
}

class _Surface extends StatefulWidget {
  const _Surface({
    required this.surface,
    required this.skin,
    required this.policy,
    required this.padding,
    required this.background,
    required this.toolRow,
    required this.coverDelay,
    required this.qualityPreview,
  });

  final EditSurfaceController surface;
  final EditSkin skin;
  final EditPolicy Function(EditPolicy preset)? policy;
  final EdgeInsets? padding;
  final Color? background;
  final Widget? toolRow;
  final Duration coverDelay;
  final ValueListenable<QualityPreviewPhase>? qualityPreview;

  @override
  State<_Surface> createState() => _SurfaceState();
}

class _SurfaceState extends State<_Surface>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _lastFrame = Duration.zero;

  // The canvas and the host's bars move in the tree with the layout.
  final GlobalKey _canvasKey = GlobalKey();
  final GlobalKey _topKey = GlobalKey();
  final GlobalKey _bottomKey = GlobalKey();

  final FocusNode _slots = FocusNode(
    debugLabel: 'EditSurface.slots',
    canRequestFocus: false,
    skipTraversal: true,
  );
  final FocusNode _bottomSlot = FocusNode(
    debugLabel: 'EditSurface.bottomSlot',
    canRequestFocus: false,
    skipTraversal: true,
  );
  bool _isTyping = false;

  EditSurfaceController get _surface => widget.surface;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onFrame);
    FocusManager.instance.addListener(_followFocus);
    _listen(_surface);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _applyPolicy();
  }

  @override
  void didUpdateWidget(_Surface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.surface != _surface) {
      _unlisten(oldWidget.surface);
      _listen(_surface);
    }
    _applyPolicy();
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_followFocus);
    _unlisten(_surface);
    _ticker.dispose();
    _slots.dispose();
    _bottomSlot.dispose();
    super.dispose();
  }

  void _listen(EditSurfaceController surface) {
    surface.place = context;
    surface.needsFrames.addListener(_updateTicker);
    surface.popups.addListener(_onPopup);
    _updateTicker();
  }

  void _unlisten(EditSurfaceController surface) {
    if (surface.place == context) surface.place = null;
    surface.needsFrames.removeListener(_updateTicker);
    surface.popups.removeListener(_onPopup);
  }

  void _applyPolicy() {
    _surface
      ..textHint = widget.skin.textHint
      ..policy = EditPolicyScope.resolve(context, policy: widget.policy)
      ..timing = MediaQuery.disableAnimationsOf(context)
          ? EditSwitchTiming.none
          : widget.skin.timing;
  }

  void _updateTicker() {
    if (_surface.needsFrames.value == _ticker.isActive) return;
    if (_ticker.isActive) {
      _ticker.stop();
    } else {
      _lastFrame = Duration.zero;
      unawaited(_ticker.start());
    }
  }

  void _onFrame(Duration elapsed) {
    final passed = elapsed - _lastFrame;
    _lastFrame = elapsed;
    _surface.advance(passed);
  }

  void _onPopup() {
    if (_surface.popups.value case final popup? when !popup.keepsKeyboard) {
      EditorFocus.letGo();
    }
  }

  static bool get _isOnButton => switch (FocusManager.instance.primaryFocus) {
    FocusNode(:final context?) =>
      Actions.maybeFind<ActivateIntent>(context) != null,
    _ => false,
  };

  static bool get _isInText =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<EditableText>() !=
      null;

  // A caption of the host's that has the focus, and not one of its buttons.
  void _followFocus() {
    final isTyping = (_slots.hasFocus || _bottomSlot.hasFocus) && _isInText;
    if (isTyping == _isTyping) return;
    _isTyping = isTyping;
    _surface.isTyping = isTyping;
  }

  @override
  Widget build(BuildContext context) => FocusScope(
    autofocus: true,
    onKeyEvent: _onKey,
    child: ListenableBuilder(
      listenable: _surface.popups,
      builder: (context, _) {
        final popup = _surface.popups.value;
        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: popup != null && !popup.keepsKeyboard,
              // What a tool puts over the picture by itself, a text's handles,
              // lies on this overlay: under the popups.
              child: Overlay.wrap(child: _buildEditor(context)),
            ),
            _PopupHost(popup: popup, skin: widget.skin),
          ],
        );
      },
    ),
  );

  // The key was for this, whatever came of it.
  static bool _taken(bool Function() run) {
    run();
    return true;
  }

  // What has the focus hears it first: a text drops what was typed.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final shortcut = EditShortcut.of(
      event,
      held: HardwareKeyboard.instance.logicalKeysPressed,
      isApple: EditShortcut.isOnApple,
      shortcuts: _surface.policy.shortcuts,
    );
    final isTaken = switch (shortcut) {
      EditShortcut.back => _taken(_surface.back),
      null => false,
      // In a text they are the text's own.
      _ when _isInText => false,
      // With nothing to undo the key is still the editor's.
      EditShortcut.undo => _surface.offersUndo && _taken(_surface.undo),
      EditShortcut.redo => _surface.offersUndo && _taken(_surface.redo),
      // A button that was gone to with the keyboard is pressed with Enter.
      EditShortcut.done when _isOnButton => false,
      EditShortcut.done => _surface.accept() || _surface.done(),
      EditShortcut.delete => _surface.delete(),
      EditShortcut.duplicate => _surface.duplicate(),
      EditShortcut.flip => _surface.flip(),
      EditShortcut.paste => _surface.paste(),
    };
    final isEscape = event.logicalKey == LogicalKeyboardKey.escape;
    return isTaken || isEscape
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  Widget _buildEditor(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _surface,
      _surface.session,
      ?_surface.slots.textPanel?.extent,
    ]),
    builder: (context, _) {
      final skin = widget.skin;
      final state = _surface.value;
      final mode = state.mode;
      final panel = mode == null ? null : skin.panelOf(mode);
      final slots = _surface.slots;
      final media = MediaQuery.of(context);
      EditSurfaceMetrics metricsOf(EditPanelLayout? panel) =>
          EditSurfaceMetrics(
            safe: media.viewPadding,
            keyboard: math.max(
              media.viewInsets.bottom,
              slots.textPanel?.extent.value ?? 0,
            ),
            bar: skin.barExtent,
            top: slots.top?.extent ?? 0,
            bottom: slots.bottom?.extent ?? 0,
            panel: panel,
            hasBars: panel == null || state.isHome,
            resting: widget.padding,
          );
      final metrics = metricsOf(panel?.layoutOf(context, _surface));
      final layout = skin.layoutOf(_surface);
      final background = widget.background ?? skin.background;
      final isEditing = _surface.session.value is EditSessionState$Editing;
      final isOpen = panel != null && !state.isHome;

      final content = EditKeyboard(
        covered: metrics.covered,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // The bars stay in reach while the item opens, to close it; the
            // tools refuse.
            layout.build(
              context,
              metrics,
              EditSurfaceRegions(
                bars: _surface.bars,
                open: _surface.panel,
                canvas: AbsorbPointer(
                  key: _canvasKey,
                  absorbing: !state.isResting || !isEditing,
                  child: _Picture(
                    surface: _surface,
                    background: background,
                    padding: layout.paddingOf(metrics),
                    resting: _surface.isBetweenTools
                        ? layout.betweenOf(metricsOf(null))
                        : layout.paddingOf(metricsOf(null)),
                    overlay: panel?.buildOverlay(context, _surface),
                    qualityPreview: widget.qualityPreview,
                    skin: skin,
                  ),
                ),
                top: switch (slots.top) {
                  final slot? => Focus(
                    key: _topKey,
                    focusNode: _slots,
                    child: slot.builder(context, _surface),
                  ),
                  null => null,
                },
                bottom: switch (slots.bottom) {
                  final slot? => Focus(
                    key: _bottomKey,
                    focusNode: _bottomSlot,
                    child: slot.builder(context, _surface),
                  ),
                  null => null,
                },
                toolRow: skin.buildToolRow(context, _surface),
                pageRow: widget.toolRow,
                modeBar: isOpen
                    ? skin.buildModeBar(
                        context,
                        _surface,
                        panel.buildActions(context, _surface),
                      )
                    : null,
                controls: panel?.buildControls(context, _surface),
                ends: widget.toolRow == null
                    ? skin.buildEnds(context, _surface)
                    : null,
                isInReach:
                    state.phase == EditSurfacePhase.leaving &&
                    _surface.timing.isInterruptible,
              ),
            ),
            if (slots.textPanel case final textPanel?)
              Builder(builder: textPanel.build),
            if (!isEditing)
              switch (skin.buildCover(context, _surface)) {
                final cover
                    when widget.coverDelay > Duration.zero &&
                        _surface.session.value is EditSessionState$Finishing =>
                  _LateCover(delay: widget.coverDelay, cover: cover),
                final cover => cover,
              },
            _NoticeHost(
              surface: _surface,
              skin: skin,
              padding: layout.noticeOf(metrics),
            ),
          ],
        ),
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          if (widget.background case final background?)
            ColoredBox(color: background)
          else
            skin.buildBackdrop(context),
          switch (EditOpening.of(context)) {
            final share? => FadeTransition(opacity: share, child: content),
            null => content,
          },
        ],
      );
    },
  );
}

/// Finishing is short most times: [cover] comes only when it is not.
class _LateCover extends StatefulWidget {
  const _LateCover({required this.delay, required this.cover});

  final Duration delay;
  final Widget cover;

  @override
  State<_LateCover> createState() => _LateCoverState();
}

class _LateCoverState extends State<_LateCover> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.delay, () => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _timer.isActive
      ? const AbsorbPointer(child: SizedBox.expand())
      : widget.cover;
}

/// The canvas with the open tool's overlay, and the way of the picture from
/// where it rests into the tool's frame.
///
/// The canvas is laid out once, for the tool; on the way it is moved and
/// scaled as a whole, so the picture, the overlay and what the engines say of
/// both stay one.
class _Picture extends StatelessWidget {
  const _Picture({
    required this.surface,
    required this.background,
    required this.padding,
    required this.resting,
    required this.overlay,
    required this.qualityPreview,
    required this.skin,
  });

  final ValueListenable<QualityPreviewPhase>? qualityPreview;
  final EditSurfaceController surface;
  final Color background;
  final EdgeInsets padding;
  final EdgeInsets resting;
  final Widget? overlay;
  final EditSkin skin;

  @override
  Widget build(BuildContext context) {
    final canvas = surface.canvas;
    final preview = surface.session.preview;
    if (canvas == null || preview == null) return const SizedBox.expand();
    final EditSurfaceController(:picture, :session) = surface;
    final isCrop = surface.value.mode == EditMode.crop;
    // The edges a cut leaves transparent are seen while nothing is worked on.
    final clip = surface.value.tool == null
        ? session.brief.outputFor(session.settings.value).clip
        : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return ListenableBuilder(
          listenable: Listenable.merge([
            picture,
            if (isCrop) session.crop.scene,
          ]),
          child: ListenableBuilder(
            listenable: Listenable.merge([
              qualityPreview,
              if (isCrop && qualityPreview != null) session.crop,
            ]),
            builder: (context, overlay) => EditCanvas(
              controller: canvas,
              preview: preview,
              padding: padding,
              clip: clip,
              excerpt: _placed(qualityPreview?.value.excerpt),
              still: _placed(qualityPreview?.value.still),
              excerptIn: isCrop ? session.crop.scene : null,
              overlay: overlay,
            ),
            child: ValueListenableBuilder(
              valueListenable: surface.samples,
              builder: (context, samples, _) => samples == null
                  ? ValueListenableBuilder(
                      valueListenable: picture,
                      child: overlay ?? const SizedBox.expand(),
                      builder: (context, share, child) => IgnorePointer(
                        ignoring: overlay == null,
                        child: Opacity(opacity: share, child: child),
                      ),
                    )
                  : skin.buildEyedropper(
                      context,
                      samples,
                      EyedropperManner.forEnvironment(
                        surface.policy.environment,
                      ),
                      surface.endTaking,
                    ),
            ),
          ),
          builder: (context, child) {
            final share = surface.value.tool == null ? 1.0 : picture.value;
            final from = _placeIn(resting.deflateRect(Offset.zero & size));
            final to =
                (isCrop ? session.crop.scene.value?.frame : null) ??
                _placeIn(padding.deflateRect(Offset.zero & size));
            final isOnTheWay = share < 1 && from != null && to != null;
            // The crop places the picture, from the frame after it is given
            // the canvas on.
            final isPlaced = !isCrop || session.crop.scene.value != null;
            return Opacity(
              opacity: isPlaced ? 1 : 0,
              child: Transform(
                transform: isOnTheWay
                    ? _way(to, Rect.lerp(from, to, share)!)
                    : Matrix4.identity(),
                child: _FadedOutside(
                  frame: isOnTheWay && isCrop && background.a < 1 ? to : null,
                  opacity: share,
                  child: CustomPaint(
                    // The crop has the whole picture; at rest there is only
                    // what is in its frame.
                    foregroundPainter: isOnTheWay && isCrop && background.a == 1
                        ? _OutsidePainter(
                            frame: to,
                            color: background.withValues(alpha: 1 - share),
                          )
                        : null,
                    child: child,
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  // Of the crop it was made with, not of one under way.
  (VideoSurface surface, {bool isShown})? _placed(
    (VideoSurface surface, {bool isShown})? layer,
  ) => switch (layer) {
    (final picture, isShown: _)
        when surface.value.mode == EditMode.crop &&
            !surface.session.crop.value.isReady =>
      (picture, isShown: false),
    _ => layer,
  };

  Rect? _placeIn(Rect area) {
    if (area.width <= 0 || area.height <= 0) return null;
    final size = surface.session.preview!.frame.size;
    final fitted = applyBoxFit(BoxFit.contain, size, area.size).destination;
    return Rect.fromCenter(
      center: area.center,
      width: fitted.width,
      height: fitted.height,
    );
  }

  static Matrix4 _way(Rect frame, Rect place) {
    final scale = place.width / frame.width;
    final move = place.center - frame.center * scale;
    return Matrix4.identity()
      ..translateByDouble(move.dx, move.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }
}

/// Fades what lies outside of [frame], where nothing can be painted over it:
/// what is behind the picture is to be seen there.
class _FadedOutside extends SingleChildRenderObjectWidget {
  const _FadedOutside({
    required this.frame,
    required this.opacity,
    required super.child,
  });

  final Rect? frame;
  final double opacity;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFadedOutside(frame, opacity);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFadedOutside renderObject,
  ) => renderObject.set(frame, opacity);
}

class _RenderFadedOutside extends RenderProxyBox {
  _RenderFadedOutside(this._frame, this._opacity);

  Rect? _frame;
  double _opacity;
  final LayerHandle<ShaderMaskLayer> _across = LayerHandle();
  final LayerHandle<ShaderMaskLayer> _down = LayerHandle();

  void set(Rect? frame, double opacity) {
    if (frame == _frame && opacity == _opacity) return;
    final wasNeeded = alwaysNeedsCompositing;
    _frame = frame;
    _opacity = opacity;
    if (wasNeeded != alwaysNeedsCompositing) markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => _frame != null;

  // The mask of one axis: a mask of both would be a picture of its own.
  Shader _maskOf(double start, double end, {required bool isAcross}) {
    final length = isAcross ? size.width : size.height;
    final outside = Color.fromRGBO(0, 0, 0, _opacity);
    const inside = Color(0xFF000000);
    final from = (start / length).clamp(0.0, 1.0);
    final to = (end / length).clamp(from, 1.0);
    return LinearGradient(
      begin: isAcross ? Alignment.centerLeft : Alignment.topCenter,
      end: isAcross ? Alignment.centerRight : Alignment.bottomCenter,
      colors: [outside, outside, inside, inside, outside, outside],
      stops: [0, from, from, to, to, 1],
    ).createShader(Offset.zero & size);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final frame = _frame;
    if (frame == null || size.isEmpty) {
      _across.layer = null;
      _down.layer = null;
      return super.paint(context, offset);
    }
    ShaderMaskLayer layer(ShaderMaskLayer? last, Shader shader) =>
        (last ?? ShaderMaskLayer())
          ..shader = shader
          ..maskRect = offset & size
          ..blendMode = BlendMode.dstIn;
    final across = _across.layer = layer(
      _across.layer,
      _maskOf(frame.left, frame.right, isAcross: true),
    );
    final down = _down.layer = layer(
      _down.layer,
      _maskOf(frame.top, frame.bottom, isAcross: false),
    );
    context.pushLayer(
      across,
      (context, offset) => context.pushLayer(down, super.paint, offset),
      offset,
    );
  }

  @override
  void dispose() {
    _across.layer = null;
    _down.layer = null;
    super.dispose();
  }
}

class _OutsidePainter extends CustomPainter {
  _OutsidePainter({required this.frame, required this.color});

  final Rect frame;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Far enough to be out of sight, whatever the way scales by.
    final all = frame.expandToInclude(Offset.zero & size).inflate(10000);
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(all)
        ..addRect(frame),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_OutsidePainter oldDelegate) =>
      oldDelegate.frame != frame || oldDelegate.color != color;
}

class _NoticeHost extends StatelessWidget {
  const _NoticeHost({
    required this.surface,
    required this.skin,
    required this.padding,
  });

  final EditSurfaceController surface;
  final EditSkin skin;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: surface.notice,
    builder: (context, notice, _) => Positioned(
      left: padding.left + skin.noticeMargin,
      right: padding.right + skin.noticeMargin,
      bottom: padding.bottom + skin.noticeMargin,
      child: AnimatedSwitcher(
        duration: skin.noticeFade,
        child: notice == null
            ? const SizedBox.shrink()
            : Semantics(
                key: ObjectKey(notice),
                liveRegion: true,
                child: skin.buildNotice(context, notice),
              ),
      ),
    ),
  );
}

/// The popup that is up. One that was built for the surface fades once it is
/// closed, and is not touched meanwhile.
class _PopupHost extends StatelessWidget {
  const _PopupHost({required this.popup, required this.skin});

  final EditPopup? popup;
  final EditSkin skin;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: Duration.zero,
    reverseDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : skin.popupFade,
    layoutBuilder: (current, previous) => Stack(
      fit: StackFit.expand,
      children: [
        for (final gone in previous)
          _PopupLane(key: gone.key, isUp: false, child: gone),
        if (current != null)
          _PopupLane(key: current.key, isUp: popup != null, child: current),
      ],
    ),
    child: switch (popup) {
      null => null,
      final popup => _Popup(key: ObjectKey(popup), popup: popup, skin: skin),
    },
  );
}

// One widget for a popup that is up and one that goes, so that it keeps its
// state on the way.
class _PopupLane extends StatelessWidget {
  const _PopupLane({required this.isUp, required this.child, super.key});

  final bool isUp;
  final Widget child;

  @override
  Widget build(BuildContext context) => BlockSemantics(
    blocking: isUp,
    child: ExcludeSemantics(
      excluding: !isUp,
      child: ExcludeFocus(
        excluding: !isUp,
        child: IgnorePointer(ignoring: !isUp, child: child),
      ),
    ),
  );
}

class _Popup extends StatelessWidget {
  const _Popup({required this.popup, required this.skin, super.key});

  final EditPopup popup;
  final EditSkin skin;

  @override
  Widget build(BuildContext context) => FocusScope(
    autofocus: !popup.keepsKeyboard,
    child: switch (popup) {
      final EditPopup$Discard popup => skin.buildDiscard(context, popup),
      EditPopup$Built(
        :final builder,
        :final barrier,
        :final isDismissible,
        :final close,
      ) =>
        Stack(
          fit: StackFit.expand,
          children: [
            ModalBarrier(
              color: barrier,
              dismissible: isDismissible,
              onDismiss: close,
            ),
            Overlay.wrap(child: Builder(builder: builder)),
          ],
        ),
    },
  );
}
