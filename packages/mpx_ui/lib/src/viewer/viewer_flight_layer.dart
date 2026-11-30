import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Links a viewer's flight to the [ViewerFlightLayer] a host mounts on the
/// surface the viewer opens from.
///
/// The host makes one per surface, mounts a [ViewerFlightLayer] with it and
/// names it to the viewer (`MediaViewer.flightLink`, or a
/// `ViewerOriginScope`'s `flightLink`); it disposes it with the surface.
final class ViewerFlightLink {
  /// Creates a link no viewer flies through yet.
  ViewerFlightLink();

  final _Changes _changes = _Changes();
  ViewerFlight? _flight;
  int _layers = 0;
  bool _disposed = false;

  /// Lets the link go; the layer and the viewer stop using it.
  void dispose() {
    _disposed = true;
    _flight = null;
    _changes.dispose();
  }
}

/// What a viewer hands its [ViewerFlightLink]: the part of its flight drawn
/// on the host's surface. Implemented by the viewer, never by a host.
abstract interface class ViewerFlight {
  /// The box the flight is laid out in: the viewer's.
  RenderBox? get space;

  /// The flight on this frame in [space]'s coordinates, sized to it; an
  /// empty box when nothing flies.
  Widget buildOnSurface(BuildContext context);
}

final class _Changes extends ChangeNotifier {
  void changed() => notifyListeners();
}

/// The viewer's side of a [ViewerFlightLink]. Not exported: a host only
/// makes, mounts and disposes links.
extension ViewerFlightLinkAttach on ViewerFlightLink {
  /// Whether a [ViewerFlightLayer] is mounted with this link.
  bool get hasLayer => !_disposed && _layers > 0;

  /// [flight] draws in the layer from now on. Called from `initState`,
  /// while the tree builds: the layer hears of it with the flight's first
  /// change ([changed]), before which nothing flies.
  void attach(ViewerFlight flight) {
    if (_disposed) return;
    _flight = flight;
  }

  /// [flight] is gone. Called from a `dispose`, while the tree is locked:
  /// the layer hears of it after the frame.
  void detach(ViewerFlight flight) {
    if (_disposed || !identical(_flight, flight)) return;
    _flight = null;
    SchedulerBinding.instance.addPostFrameCallback((_) => changed());
  }

  /// The flight changed: the layer builds it again on this frame.
  void changed() {
    if (_disposed) return;
    _changes.changed();
  }
}

/// The place on a host's surface where a viewer draws the part of its
/// flight that lies under the surface's own chrome.
///
/// Mounted over the surface's content (a list, a grid) and under its chrome
/// (a header, a composer, bars, their glass), it draws the flying picture
/// there while a viewer named the same [link] opens or closes, so the
/// chrome covers the flight exactly as it covers the item: a bar's glass
/// blurs it, and nothing cuts it at the bar's edge. It draws nothing
/// otherwise and takes no touches.
///
/// The viewer still draws the flight in its own route too, over its
/// background, cut to the origin's clip (`GalleryOrigin.clip`, the part of
/// the surface its chrome leaves visible): the background dims the surface
/// as it comes in, the layer with it, so what shows above the chrome is
/// the viewer's picture and what shows under the chrome is the layer's.
/// The layer cuts its picture to its own box only, so it is mounted over
/// the box the content draws in.
class ViewerFlightLayer extends StatefulWidget {
  /// A layer for the viewers that fly through [link].
  const ViewerFlightLayer({required this.link, super.key});

  /// The link the viewer names.
  final ViewerFlightLink link;

  @override
  State<ViewerFlightLayer> createState() => _ViewerFlightLayerState();
}

class _ViewerFlightLayerState extends State<ViewerFlightLayer> {
  @override
  void initState() {
    super.initState();
    _join(widget.link);
  }

  @override
  void didUpdateWidget(ViewerFlightLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.link, widget.link)) return;
    _leave(oldWidget.link);
    _join(widget.link);
  }

  @override
  void dispose() {
    _leave(widget.link);
    super.dispose();
  }

  void _join(ViewerFlightLink link) {
    if (link._disposed) return;
    link._layers++;
    link._changes.addListener(_changed);
  }

  void _leave(ViewerFlightLink link) {
    if (link._disposed) return;
    link._layers--;
    link._changes.removeListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final flight = widget.link._flight;
    return IgnorePointer(
      child: _FlightSpace(
        viewer: flight?.space,
        // Built in layout, after the content under it is laid out: the
        // flight reads the item's place on this frame, as the viewer's own
        // copy does.
        child: LayoutBuilder(
          builder: (context, _) =>
              flight?.buildOnSurface(context) ?? const SizedBox.shrink(),
        ),
      ),
    );
  }
}

// Draws its child, laid out in the viewer's box, where the viewer's box is
// on screen: whatever transforms stand between the layer and the screen (a
// surface zoomed behind the viewer) are undone for it. Cut to its own box.
class _FlightSpace extends SingleChildRenderObjectWidget {
  const _FlightSpace({required this.viewer, super.child});

  final RenderBox? viewer;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFlightSpace()..viewer = viewer;

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFlightSpace renderObject,
  ) => renderObject.viewer = viewer;
}

class _RenderFlightSpace extends RenderProxyBox {
  RenderBox? _viewer;
  set viewer(RenderBox? value) {
    if (identical(value, _viewer)) return;
    _viewer = value;
    markNeedsPaint();
  }

  @override
  void performLayout() {
    // The flight sizes itself to the viewer's box.
    child?.layout(const BoxConstraints());
    size = constraints.biggest;
  }

  // From the viewer's box to this one, or null when either is not on
  // screen or a transform between them squashes the plane.
  Matrix4? get _fromViewer {
    final viewer = _viewer;
    if (viewer == null || !viewer.attached || !attached) return null;
    final toScreen = Matrix4.tryInvert(getTransformTo(null));
    if (toScreen == null) return null;
    return toScreen..multiply(viewer.getTransformTo(null));
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final from = _fromViewer;
    if (from != null) transform.multiply(from);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      false;

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    final from = _fromViewer;
    if (child == null || from == null || child.size.isEmpty) {
      layer = null;
      return;
    }
    layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      (context, offset) => context.pushTransform(
        needsCompositing,
        offset,
        from,
        (context, offset) => context.paintChild(child, offset),
      ),
      oldLayer: layer as ClipRectLayer?,
    );
  }
}
