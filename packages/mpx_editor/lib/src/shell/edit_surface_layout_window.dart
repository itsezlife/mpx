import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_editor/src/shell/edit_surface_layout.dart';

/// The layout of a window: the picture in the middle, and under it one bar
/// that floats over the window, or two in a tool with controls. It is the same
/// at every width.
///
/// The bar of the open tool takes the place of the row of tools, and its
/// controls lie over it, as wide as it. Both come from under the window and go
/// there, whole. The picture has the same place in every tool, unless the
/// controls are higher than a bar.
@immutable
final class EditSurfaceLayout$Window extends EditSurfaceLayout {
  /// Creates the layout.
  const EditSurfaceLayout$Window({
    required this.around,
    required this.width,
    required this.side,
    required this.floor,
    required this.gap,
    required this.travel,
  });

  /// Kept free around the picture: to the window's edges, and at the bottom to
  /// the bars.
  final EdgeInsets around;

  /// How wide the bars are where the window has the room.
  final double width;

  /// Kept free beside the bars where it has not.
  final double side;

  /// Under the lowest bar.
  final double floor;

  /// Between two bars.
  final double gap;

  /// How far under the window's top a bar is when it is gone, in heights of
  /// the window.
  final double travel;

  double _floorOf(EditSurfaceMetrics metrics) =>
      math.max(metrics.safe.bottom, metrics.hasBars ? 0 : metrics.keyboard) +
      floor;

  // From the window's bottom to the top of the bars, for controls of [extent].
  double _barsOf(EditSurfaceMetrics metrics, double extent) => [
    _floorOf(metrics) + metrics.bar,
    if (metrics.hasBars && metrics.bottom > 0) metrics.bottom,
    if (extent > 0) extent,
  ].reduce((sum, part) => sum + gap + part);

  @override
  EdgeInsets paddingOf(EditSurfaceMetrics metrics) {
    final EditSurfaceMetrics(:panel, :safe, :resting) = metrics;
    if (panel == null && resting != null) return resting;
    // Room for the second bar where there is only one: the picture stands when
    // it comes.
    final extent = math.max(panel?.extent ?? 0, metrics.bar);
    return EdgeInsets.fromLTRB(
          safe.left,
          safe.top + (metrics.hasBars ? metrics.top : 0),
          safe.right,
          _barsOf(metrics, extent),
        ) +
        around +
        (panel?.margin ?? EdgeInsets.zero);
  }

  @override
  EdgeInsets noticeOf(EditSurfaceMetrics metrics) => EdgeInsets.only(
    left: metrics.safe.left,
    right: metrics.safe.right,
    bottom: math.max(
      _barsOf(metrics, metrics.panel?.extent ?? 0),
      metrics.keyboard,
    ),
  );

  @override
  Widget build(
    BuildContext context,
    EditSurfaceMetrics metrics,
    EditSurfaceRegions regions,
  ) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      final EditSurfaceMetrics(:safe, :bar, :hasBars) = metrics;
      final EditSurfaceRegions(:bars, :open, :modeBar, :controls) = regions;
      final EditSurfaceRegions(:top, :bottom, :pageRow) = regions;
      final wide = math.max<double>(
        0,
        math.min(width, size.width - safe.horizontal - 2 * side),
      );
      final low = _floorOf(metrics);
      Widget floating(
        ValueListenable<double> share,
        Widget child, {
        required double bottom,
        required double height,
      }) => Positioned(
        left: safe.left + (size.width - safe.horizontal - wide) / 2,
        width: wide,
        bottom: bottom,
        height: height,
        child: EditSliding(
          share: share,
          // As far as the lowest one goes: they keep together.
          distance: math.max(
            0,
            travel * size.height - (size.height - low - bar),
          ),
          isInReach: regions.isInReach,
          child: child,
        ),
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          regions.canvas,
          if ((controls, metrics.panel?.extent) case (
            final controls?,
            final extent?,
          ) when extent > 0)
            floating(
              open,
              controls,
              bottom: _barsOf(metrics, 0) + gap,
              height: extent,
            ),
          if (top != null)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: EditComing(
                share: bars,
                from: const Offset(0, -0.5),
                child: Padding(padding: safe.copyWith(bottom: 0), child: top),
              ),
            ),
          if (pageRow != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: bar + safe.bottom,
              child: EditComing(
                share: bars,
                from: const Offset(0, 0.5),
                child: pageRow,
              ),
            )
          else
            floating(
              bars,
              regions.toolRow,
              bottom: safe.bottom + floor,
              height: bar,
            ),
          if (bottom != null)
            Positioned(
              left: safe.left,
              right: safe.right,
              bottom: math.max(
                safe.bottom + floor + bar + gap,
                metrics.keyboard,
              ),
              child: EditComing(
                share: bars,
                from: const Offset(0, 0.5),
                child: bottom,
              ),
            ),
          if (modeBar != null)
            floating(open, modeBar, bottom: low, height: bar),
        ],
      );
    },
  );

  @override
  bool operator ==(Object other) =>
      other is EditSurfaceLayout$Window &&
      other.around == around &&
      other.width == width &&
      other.side == side &&
      other.floor == floor &&
      other.gap == gap &&
      other.travel == travel;

  @override
  int get hashCode => Object.hash(around, width, side, floor, gap, travel);
}

/// A region that comes from under its place and goes there, whole, for a
/// layout. All gone it is not painted and takes neither pointers nor focus,
/// and keeps its state.
class EditSliding extends StatelessWidget {
  /// Shows [child] as much as [share] says.
  const EditSliding({
    required this.share,
    required this.distance,
    required this.child,
    this.isInReach = false,
    super.key,
  });

  /// 0 for gone, 1 for there.
  final ValueListenable<double> share;

  /// How far under its place it is when it is gone.
  final double distance;

  /// Whether it takes pointers on the way.
  final bool isInReach;

  /// The region.
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: share,
    child: child,
    builder: (context, share, child) => Visibility(
      visible: share > 0,
      maintainState: true,
      child: ExcludeFocus(
        excluding: share == 0,
        child: IgnorePointer(
          ignoring: share < 1 && !isInReach,
          child: Transform.translate(
            offset: Offset(0, distance * (1 - share)),
            child: child,
          ),
        ),
      ),
    ),
  );
}
