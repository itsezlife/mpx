import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mpx_editor/src/shell/edit_surface_layout.dart';

/// The layout of a wide window: the picture on the left, and on the right, in
/// every language, a column with the row of tools at its top, the open tool's
/// controls under it and what leaves the tool at its foot.
///
/// The row of tools stays while a tool is open, so another one is one click
/// away. Outside of the tools the column has no plate: the picture has the
/// whole surface, and the bars lie over it. The host's bars keep to the left
/// of the column.
final class EditSurfaceLayout$Wide extends EditSurfaceLayout {
  /// Creates the layout.
  const EditSurfaceLayout$Wide({
    this.column = 360,
    this.margin = 8,
    this.plate = const Color(0xFF212121),
  });

  /// The width of the column, beside what the device's edge takes.
  final double column;

  /// Over the row of tools and under what leaves the tool.
  final double margin;

  /// Behind the column while a tool is open. It is to be opaque: a picture
  /// that is zoomed in passes under it.
  final Color plate;

  double _floor(EditSurfaceMetrics metrics) =>
      math.max(metrics.safe.bottom, metrics.keyboard);

  double _right(EditSurfaceMetrics metrics) => metrics.safe.right + column;

  @override
  EdgeInsets paddingOf(EditSurfaceMetrics metrics) {
    final EditSurfaceMetrics(:panel, :safe, :hasBars) = metrics;
    if (panel == null) return metrics.resting ?? EdgeInsets.zero;
    return EdgeInsets.fromLTRB(
          safe.left,
          safe.top + (hasBars ? metrics.top : 0),
          _right(metrics),
          _floor(metrics) + (hasBars ? metrics.bottom : 0),
        ) +
        panel.margin;
  }

  // The column stays, so the picture keeps clear of it.
  @override
  EdgeInsets betweenOf(EditSurfaceMetrics metrics) {
    final EditSurfaceMetrics(:safe) = metrics;
    return safe.copyWith(right: _right(metrics));
  }

  @override
  EdgeInsets noticeOf(EditSurfaceMetrics metrics) => EdgeInsets.only(
    left: metrics.safe.left,
    right: _right(metrics),
    bottom: _floor(metrics) + (metrics.hasBars ? metrics.bottom : 0),
  );

  @override
  Widget build(
    BuildContext context,
    EditSurfaceMetrics metrics,
    EditSurfaceRegions regions,
  ) {
    final EditSurfaceMetrics(:safe) = metrics;
    final EditSurfaceRegions(:bars, :top, :bottom, :pageRow) = regions;
    return Stack(
      fit: StackFit.expand,
      children: [
        regions.canvas,
        if (top != null)
          Positioned(
            left: 0,
            right: _right(metrics),
            top: 0,
            child: EditComing(
              share: bars,
              from: const Offset(0, -0.5),
              child: Padding(
                padding: safe.copyWith(right: 0, bottom: 0),
                child: top,
              ),
            ),
          ),
        if (bottom != null)
          Positioned(
            left: safe.left,
            right: _right(metrics),
            bottom: math.max(
              metrics.safe.bottom + (pageRow == null ? 0 : metrics.bar),
              metrics.keyboard,
            ),
            child: EditComing(
              share: bars,
              from: const Offset(0, 0.5),
              child: bottom,
            ),
          ),
        if (pageRow != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: metrics.bar + safe.bottom,
            child: EditComing(
              share: bars,
              from: const Offset(0, 0.5),
              child: pageRow,
            ),
          ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: _right(metrics),
          child: FocusTraversalGroup(
            // The insets are in the places already.
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(padding: EdgeInsets.zero),
              child: _buildColumn(context, metrics, regions),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildColumn(
    BuildContext context,
    EditSurfaceMetrics metrics,
    EditSurfaceRegions regions,
  ) {
    final EditSurfaceMetrics(:safe, :bar, :panel) = metrics;
    final EditSurfaceRegions(:bars, :open, :modeBar, :controls, :ends) =
        regions;
    final floor = _floor(metrics);
    Widget foot(ValueListenable<double> share, Widget child) => Positioned(
      left: 0,
      right: safe.right,
      bottom: floor + margin,
      height: bar,
      child: EditComing(share: share, from: Offset.zero, child: child),
    );
    return Stack(
      children: [
        if (panel != null)
          Positioned.fill(
            child: metrics.hasBars
                ? ColoredBox(color: plate)
                : EditComing(
                    share: _Rest(bars),
                    from: Offset.zero,
                    child: ColoredBox(color: plate),
                  ),
          ),
        Positioned(
          left: 0,
          right: safe.right,
          top: safe.top + margin,
          height: bar,
          child: regions.pageRow == null || metrics.hasBars && panel != null
              ? regions.toolRow
              : EditComing(
                  share: _Rest(bars),
                  from: Offset.zero,
                  child: regions.toolRow,
                ),
        ),
        if (panel != null && controls != null)
          Positioned(
            left: 0,
            right: safe.right,
            top: safe.top + margin + bar,
            bottom: floor + margin + bar,
            child: EditComing(
              share: open,
              from: Offset.zero,
              child: panel.fillsColumn
                  ? controls
                  : SingleChildScrollView(
                      child: SizedBox(height: panel.extent, child: controls),
                    ),
            ),
          ),
        if (ends != null) foot(bars, ends),
        if (modeBar != null) foot(open, modeBar),
      ],
    );
  }
}

/// What the bars leave: the plate is there as long as they are not.
@immutable
class _Rest extends ValueListenable<double> {
  const _Rest(this._bars);

  final ValueListenable<double> _bars;

  @override
  double get value => 1 - _bars.value;

  @override
  void addListener(VoidCallback listener) => _bars.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _bars.removeListener(listener);

  @override
  bool operator ==(Object other) => other is _Rest && other._bars == _bars;

  @override
  int get hashCode => Object.hash(_Rest, _bars);
}
