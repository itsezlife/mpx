import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/viewer/viewer_policy.dart';

/// Where a viewer tells the scale the surfaces behind it are drawn at
/// (`ViewerPolicy.backdropScale`), for every [ViewerBackdropZoom] below.
///
/// A host puts it above its navigator (an app's builder), so a viewer pushed
/// as a route and the pages under it share it; a viewer given its own
/// `onBackdropScale` reports there instead. The scale runs here, so one the
/// policy moves on its own (`ViewerPolicy.backdropMotion`) settles after
/// the viewer's route is gone.
class ViewerBackdropScope extends StatefulWidget {
  /// Shares a backdrop scale with [child].
  const ViewerBackdropScope({required this.child, super.key});

  /// The app, or the part that holds the viewer and the surfaces it covers.
  final Widget child;

  /// The scale of the nearest scope above [context], or null.
  static ViewerBackdropScale? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_ViewerBackdropInherited>()?.scale;

  @override
  State<ViewerBackdropScope> createState() => _ViewerBackdropScopeState();
}

class _ViewerBackdropScopeState extends State<ViewerBackdropScope>
    with SingleTickerProviderStateMixin {
  late final ViewerBackdropScale _scale = ViewerBackdropScale(vsync: this);

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _ViewerBackdropInherited(scale: _scale, child: widget.child);
}

class _ViewerBackdropInherited extends InheritedWidget {
  const _ViewerBackdropInherited({required this.scale, required super.child});

  final ViewerBackdropScale scale;

  @override
  bool updateShouldNotify(_ViewerBackdropInherited oldWidget) =>
      !identical(scale, oldWidget.scale);
}

/// The scale the surfaces behind a viewer are drawn at, and which of them
/// ([layer]): set at once, frame by frame with the flight, or run to a
/// value on its own ([animateTo]).
///
/// A scale set after it was disposed (a viewer's reset in the frame after
/// its scope went) is ignored.
final class ViewerBackdropScale extends ValueNotifier<double> {
  /// A scale at 1, ticking on [vsync].
  ViewerBackdropScale({required TickerProvider vsync})
    : _motion = AnimationController(vsync: vsync),
      super(1) {
    _motion.addListener(_step);
  }

  final AnimationController _motion;
  double _from = 1;
  double _to = 1;
  Curve _curve = Curves.linear;
  bool _gone = false;
  ViewerBackdropLayer _layer = ViewerBackdropLayer.surface;

  /// Which zooms draw at the scale; the others stay at 1.
  ViewerBackdropLayer get layer => _layer;

  set layer(ViewerBackdropLayer layer) {
    if (_gone || layer == _layer) return;
    _layer = layer;
    notifyListeners();
  }

  /// Sets the scale at once, stopping a run to a value.
  @override
  set value(double value) {
    if (_gone) return;
    if (_motion.isAnimating) _motion.stop();
    super.value = value;
  }

  /// Runs the scale from where it is to [target] over [duration] on
  /// [curve], on its own: no one has to set it frame by frame, and it goes
  /// on when the viewer that started it is gone.
  void animateTo(
    double target, {
    required Duration duration,
    required Curve curve,
  }) {
    if (_gone) return;
    if (duration <= Duration.zero) {
      value = target;
      return;
    }
    _from = super.value;
    _to = target;
    _curve = curve;
    _motion
      ..duration = duration
      ..forward(from: 0);
  }

  void _step() {
    final t = _curve.transform(_motion.value);
    super.value = _from + (_to - _from) * t;
  }

  @override
  void dispose() {
    _gone = true;
    _motion.dispose();
    super.dispose();
  }
}

/// A surface a viewer covers, drawn at the scale the viewer reports through
/// the nearest [ViewerBackdropScope] when it scales this [layer]: it grows
/// (or shrinks) a little about its centre as the viewer opens and settles
/// back as a dismiss drag pulls the picture away. Without a scope it is
/// drawn as it is.
///
/// A host marks the whole surface ([ViewerBackdropLayer.surface]) and its
/// scrolling content under the fixed bars ([ViewerBackdropLayer.content]);
/// the viewer's policy picks which one scales.
class ViewerBackdropZoom extends StatelessWidget {
  /// Zooms [child] with the viewer above it.
  const ViewerBackdropZoom({
    required this.child,
    this.layer = ViewerBackdropLayer.surface,
    super.key,
  });

  /// Which part of the surface [child] is.
  final ViewerBackdropLayer layer;

  /// The surface.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scale = ViewerBackdropScope.maybeOf(context);
    if (scale == null) return child;
    // Always the same transform, at 1 too: a wrapper that came and went
    // with the scale would rebuild the surface's whole subtree, its state
    // with it, each time a viewer opened.
    return ValueListenableBuilder<double>(
      valueListenable: scale,
      child: child,
      builder: (context, value, child) => Transform.scale(
        scale: scale.layer == layer ? value : 1,
        child: child,
      ),
    );
  }
}
