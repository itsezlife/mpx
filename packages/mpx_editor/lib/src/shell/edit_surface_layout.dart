import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_editor/src/shell/edit_skin.dart';

/// Where the regions of the surface lie, and how they come and go.
///
/// A layout knows no tool and no look. The canvas is always as large as the
/// surface: what lies over it is said in [paddingOf].
abstract class EditSurfaceLayout {
  /// For the layouts.
  const EditSurfaceLayout();

  /// What the regions of [metrics] leave uncovered of the canvas, for the
  /// picture to lie in.
  EdgeInsets paddingOf(EditSurfaceMetrics metrics);

  /// Where the picture passes on the way from one tool to another, with the
  /// [metrics] of no tool: where it rests outside of the tools, unless
  /// something stays that would cover it.
  EdgeInsets betweenOf(EditSurfaceMetrics metrics) => paddingOf(metrics);

  /// What a notice keeps clear of: it stands at the bottom of the rest.
  EdgeInsets noticeOf(EditSurfaceMetrics metrics) {
    final EditSurfaceMetrics(:safe, :keyboard) = metrics;
    final covered = metrics.panel == null
        ? safe.bottom + metrics.bar + metrics.bottom
        : paddingOf(metrics).bottom;
    return EdgeInsets.only(
      left: safe.left,
      right: safe.right,
      bottom: math.max(covered, keyboard),
    );
  }

  /// Lays [regions] out over the whole surface, the canvas lowest.
  Widget build(
    BuildContext context,
    EditSurfaceMetrics metrics,
    EditSurfaceRegions regions,
  );
}

/// The measures a layout works with.
@immutable
final class EditSurfaceMetrics {
  /// Creates the measures.
  const EditSurfaceMetrics({
    required this.safe,
    required this.keyboard,
    required this.bar,
    required this.top,
    required this.bottom,
    required this.panel,
    required this.hasBars,
    this.resting,
  });

  /// What the device's edges take.
  final EdgeInsets safe;

  /// How much of the bottom the on-screen keyboard covers, or the host's
  /// panel in its place, at this moment of its way.
  final double keyboard;

  /// The height of the row of tools and of the open tool's bar.
  final double bar;

  /// The heights of the host's bars.
  final double top;

  /// See [top].
  final double bottom;

  /// The room of the open tool; null outside of the tools.
  final EditPanelLayout? panel;

  /// Whether the bars around the picture belong to what is open: outside of
  /// the tools, and in the tool the surface rests in.
  final bool hasBars;

  /// How much of the [bar] at the bottom is under the [keyboard], from 0 to 1.
  double get covered => bar <= 0
      ? (keyboard > safe.bottom ? 1 : 0)
      : ((keyboard - safe.bottom) / bar).clamp(0, 1);

  /// Kept free around the picture outside of the tools, where the surface
  /// takes the place of something that shows it there. The bars may lie over
  /// the picture then. Null where the layout chooses the place.
  final EdgeInsets? resting;

  @override
  bool operator ==(Object other) =>
      other is EditSurfaceMetrics &&
      other.safe == safe &&
      other.keyboard == keyboard &&
      other.bar == bar &&
      other.top == top &&
      other.bottom == bottom &&
      other.panel == panel &&
      other.hasBars == hasBars &&
      other.resting == resting;

  @override
  int get hashCode =>
      Object.hash(safe, keyboard, bar, top, bottom, panel, hasBars, resting);
}

/// The regions, each ready to be placed. They keep their size and state while
/// they are away; [bars] and [open] say how much of them is there.
@immutable
final class EditSurfaceRegions {
  /// Creates the regions.
  const EditSurfaceRegions({
    required this.canvas,
    required this.bars,
    required this.open,
    required this.toolRow,
    this.top,
    this.bottom,
    this.modeBar,
    this.controls,
    this.ends,
    this.pageRow,
    this.isInReach = false,
  });

  /// The picture and the open tool's overlay, as large as the surface.
  final Widget canvas;

  /// How much of [top], [bottom] and [toolRow] is there.
  final ValueListenable<double> bars;

  /// How much of [modeBar] and [controls] is there.
  final ValueListenable<double> open;

  /// The host's bar at the top.
  final Widget? top;

  /// The host's bar by the tools.
  final Widget? bottom;

  /// What enters a tool.
  final Widget toolRow;

  /// What leaves the open tool; null outside of the tools and in the tool the
  /// surface rests in.
  final Widget? modeBar;

  /// The controls of the open tool.
  final Widget? controls;

  /// What closes and finishes the edit, where the skin has it apart from the
  /// [toolRow]. It comes and goes with the [bars].
  final Widget? ends;

  /// The row of the page the surface took the place of, at the bottom of it:
  /// in place of the [toolRow] outside of the tools.
  final Widget? pageRow;

  /// Whether what goes may still be tapped, as another tool may be chosen on
  /// the way.
  final bool isInReach;
}

/// The layout of a phone: the picture over the whole surface, the host's bar
/// at the top, the rest at the bottom. The open tool's bar takes the place of
/// the row of tools and its controls stand on it. The keyboard comes over that
/// bar, which fades under it, and lifts the controls from there: a tool that is
/// typed in shows what leaves the typing where it is seen ([EditKeyboard]).
final class EditSurfaceLayout$Narrow extends EditSurfaceLayout {
  /// Creates the layout.
  const EditSurfaceLayout$Narrow();

  @override
  EdgeInsets paddingOf(EditSurfaceMetrics metrics) {
    final EditSurfaceMetrics(:panel, :safe, :bar) = metrics;
    if (panel == null) return metrics.resting ?? EdgeInsets.zero;
    final covered = metrics.hasBars
        ? EdgeInsets.only(
            top: safe.top + metrics.top,
            bottom: safe.bottom + bar + metrics.bottom,
          )
        : EdgeInsets.only(top: safe.top, bottom: _floor(metrics));
    return covered +
        EdgeInsets.only(bottom: panel.extent) +
        panel.margin +
        EdgeInsets.only(left: safe.left, right: safe.right);
  }

  // What the controls stand on: the bar, or the keyboard over it.
  double _floor(EditSurfaceMetrics metrics) =>
      math.max(metrics.safe.bottom + metrics.bar, metrics.keyboard);

  @override
  Widget build(
    BuildContext context,
    EditSurfaceMetrics metrics,
    EditSurfaceRegions regions,
  ) {
    final EditSurfaceMetrics(:safe, :bar) = metrics;
    final EditSurfaceRegions(:bars, :open, :top, :bottom) = regions;
    final EditSurfaceRegions(:modeBar, :controls) = regions;
    final controlsExtent = metrics.panel?.extent ?? 0;
    return Stack(
      fit: StackFit.expand,
      children: [
        regions.canvas,
        if (controls != null)
          Positioned(
            left: safe.left,
            right: safe.right,
            bottom: metrics.hasBars
                ? safe.bottom + bar + metrics.bottom
                : _floor(metrics),
            height: controlsExtent,
            child: EditComing(
              share: open,
              from: const Offset(0, 0.25),
              child: controls,
            ),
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
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: bar + safe.bottom,
          child: EditComing(
            share: bars,
            from: const Offset(0, 0.5),
            child: regions.pageRow ?? regions.toolRow,
          ),
        ),
        if (bottom != null)
          Positioned(
            left: safe.left,
            right: safe.right,
            bottom: math.max(safe.bottom + bar, metrics.keyboard),
            child: EditComing(
              share: bars,
              from: const Offset(0, 0.5),
              child: bottom,
            ),
          ),
        if (modeBar != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: bar + safe.bottom,
            child: EditComing(
              share: open,
              from: const Offset(0, 0.5),
              child: _Covered(share: metrics.covered, child: modeBar),
            ),
          ),
      ],
    );
  }
}

/// Fades [child] as the keyboard comes over it.
class _Covered extends StatelessWidget {
  const _Covered({required this.share, required this.child});

  final double share;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: share > 0,
    child: ExcludeFocus(
      excluding: share > 0,
      child: ExcludeSemantics(
        excluding: share > 0,
        child: Opacity(opacity: 1 - share, child: child),
      ),
    ),
  );
}

/// How much of the bar at the bottom is under the on-screen keyboard, or under
/// the host's panel in its place, for what is built inside of an
/// `EditSurface`. It is the surface's own measure, frame by frame: a control
/// that goes by it needs neither the insets nor a motion of its own.
class EditKeyboard extends InheritedWidget {
  /// Tells [child] of [covered].
  const EditKeyboard({required this.covered, required super.child, super.key});

  /// From 0 to 1.
  final double covered;

  /// Whether it is there, half way or more; false without a surface.
  static bool isUpOf(BuildContext context) =>
      (context.dependOnInheritedWidgetOfExactType<EditKeyboard>()?.covered ??
          0) >=
      0.5;

  @override
  bool updateShouldNotify(EditKeyboard oldWidget) =>
      oldWidget.covered != covered;
}

/// A region that comes in from beside its place and fades, for a layout. All
/// gone it is not painted and takes neither pointers nor focus, and keeps its
/// state.
class EditComing extends StatelessWidget {
  /// Shows [child] as much as [share] says.
  const EditComing({
    required this.share,
    required this.from,
    required this.child,
    super.key,
  });

  /// 0 for gone, 1 for there.
  final ValueListenable<double> share;

  /// Where it comes from, in shares of its own size.
  final Offset from;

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
          ignoring: share < 1,
          child: FractionalTranslation(
            translation: from * (1 - share),
            child: Opacity(opacity: share, child: child),
          ),
        ),
      ),
    ),
  );
}
