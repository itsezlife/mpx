import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/editor_skin.dart';
import 'package:mpx_editor/src/text/text.dart';

/// The whole editor in a route of its own, for a host without a viewer to
/// mount an `EditSurface` in.
abstract final class MediaEditor {
  // Two taps on what opens it, before the route covers that.
  static final Expando<Object> _open = Expando();

  /// Edits [item] for [scenario] over the closest navigator (the root one with
  /// [useRootNavigator]) and returns what came of it; null when the user
  /// closed the editor or changed nothing, unless the scenario always makes a
  /// result.
  ///
  /// [files] keeps the result's files, [encoder] writes the still and
  /// [animationEncoder] a sticker that moves (see
  /// [EditSession.animationEncoder]). To open an
  /// earlier edit again, give its `EditResult.encoded` as [saved] and its
  /// settings as [settings], with the untouched original as [item].
  ///
  /// [slots] and [entityPicture] are the host's part, [look] or a whole [skin]
  /// what it looks like (the platform's [EditorLook.forEnvironment] without
  /// either), [policy] how it behaves, as in [EditSurface.policy].
  ///
  /// [qualityPreview] makes what shows a video in the quality the user
  /// chooses, once per call and before the session is loaded. The host closes
  /// it when the call completes, before the video's player goes.
  ///
  /// Opening closes the keyboard and nothing opens it again. The system's
  /// back goes one level back in the editor. A second call while an editor is
  /// open on the same navigator is dropped and returns null.
  static Future<EditResult?> open(
    BuildContext context, {
    required EditItem item,
    required EditScenario scenario,
    required EditFiles files,
    required PixelEncoder encoder,
    AnimationEncoder? animationEncoder,
    Uint8List? saved,
    ExportSettings settings = const ExportSettings(),
    EditSlots slots = const EditSlots(),
    EntityPicture? entityPicture,
    EditorMemory? memory,
    EntityTextLook textLook = const EntityTextLook(),
    EditAngle? suggestedAngle,
    EditPolicy Function(EditPolicy preset)? policy,
    EditorLook? look,
    EditSkin? skin,
    SessionQualityPreview Function(EditSession session)? qualityPreview,
    bool useRootNavigator = false,
  }) async {
    final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
    if (_open[navigator] != null) return null;

    // The pusher's scope and style: the route is not under them.
    final scope = context
        .getInheritedWidgetOfExactType<EditPolicyScope>()
        ?.policy;
    final opened = EditPolicyScope.resolve(context, policy: policy);
    final surface = EditSurfaceController(
      session: EditSession(
        item: item,
        brief: opened.briefFor(scenario, item.kind),
        files: files,
        encoder: encoder,
        animationEncoder: animationEncoder,
        saved: saved,
        settings: settings,
        policy: opened.session,
        entityPicture: entityPicture,
        memory: memory,
        textLook: textLook,
        suggestedAngle: suggestedAngle,
      ),
      slots: slots,
      policy: opened,
      memory: memory,
    );
    final shown =
        skin ??
        EditorSkin(look ?? EditorLook.forEnvironment(opened.environment));
    final mark = _open[navigator] = surface;
    unawaited(
      navigator.push(
        _EditorRoute(
          surface: surface,
          style: EditorTextRoot.styleOf(context),
          skin: shown,
          scope: scope,
          policy: policy,
          qualityPreview: qualityPreview?.call(surface.session),
          duration: MediaQuery.maybeDisableAnimationsOf(context) ?? false
              ? Duration.zero
              : shown.opening,
          onGone: () {
            if (_open[navigator] == mark) _open[navigator] = null;
          },
        ),
      ),
    );
    return surface.ended;
  }
}

class _EditorRoute extends PageRoute<void> {
  _EditorRoute({
    required this.surface,
    required this.style,
    required this.skin,
    required this.scope,
    required this.policy,
    required this.qualityPreview,
    required this.duration,
    required this.onGone,
  });

  final EditSurfaceController surface;
  final TextStyle style;
  final EditSkin skin;
  final EditPolicy Function(EditPolicy preset)? scope;
  final EditPolicy Function(EditPolicy preset)? policy;
  final SessionQualityPreview? qualityPreview;
  final Duration duration;
  final VoidCallback onGone;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get opaque => skin.isOpaque;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => duration;

  @override
  TickerFuture didPush() {
    unawaited(surface.ended.then((_) => _leave()));
    return super.didPush();
  }

  void _leave() {
    if (!isActive) return;
    // Something of the host's may lie over it.
    if (isCurrent) {
      navigator!.pop();
    } else {
      navigator!.removeRoute(this);
    }
  }

  @override
  bool didPop(void result) {
    onGone();
    return super.didPop(result);
  }

  // Once nothing shows it any more, however it went.
  @override
  void dispose() {
    onGone();
    super.dispose();
    surface.dispose();
    surface.session.dispose();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) surface.back();
    },
    child: Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: EditorTextRoot.over(style, switch (EditSurface(
        controller: surface,
        skin: skin,
        policy: policy,
        qualityPreview: qualityPreview,
      )) {
        final editor when scope != null => EditPolicyScope(
          policy: scope!,
          child: editor,
        ),
        final editor => editor,
      }),
    ),
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => skin.buildOpening(context, animation, child);
}
