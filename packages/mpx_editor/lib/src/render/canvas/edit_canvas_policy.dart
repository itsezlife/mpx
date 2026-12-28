import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';

/// How the canvas zooms.
@immutable
final class EditCanvasPolicy {
  /// Creates a policy; the defaults are [$Mobile]'s.
  const EditCanvasPolicy({
    this.minZoom = 1,
    this.maxZoom = 3,
    this.scrollStep = 1.15,
    this.overpull = 1 / 3,
    this.settle = const Duration(milliseconds: 250),
    this.settleCurve = Curves.easeOutCubic,
  }) : assert(minZoom > 0 && minZoom <= maxZoom, 'minZoom is up to maxZoom.'),
       assert(scrollStep >= 1, 'scrollStep is at least 1.');

  /// Android's and iOS's behaviour.
  static const EditCanvasPolicy $Mobile = EditCanvasPolicy();

  /// The behaviour of macOS, Windows, Linux and a browser: a mouse reaches
  /// further in.
  static const EditCanvasPolicy $Pointer = EditCanvasPolicy(maxZoom: 8);

  /// The preset for [environment].
  static EditCanvasPolicy forEnvironment(EditEnvironment environment) =>
      switch (environment.platform) {
        EditPlatform.android || EditPlatform.iOS => $Mobile,
        EditPlatform.macOS ||
        EditPlatform.desktop ||
        EditPlatform.web => $Pointer,
      };

  /// The smallest zoom a gesture leaves; 1 shows the result whole.
  final double minZoom;

  /// The largest zoom a gesture leaves.
  final double maxZoom;

  /// How much one notch of a scroll zooms; 1 for not at all.
  final double scrollStep;

  /// How far the picture follows a finger past its edge, as a share of the
  /// way.
  final double overpull;

  /// How long the picture takes to come back inside the limits.
  final Duration settle;

  /// How it comes back.
  final Curve settleCurve;

  @override
  bool operator ==(Object other) =>
      other is EditCanvasPolicy &&
      other.minZoom == minZoom &&
      other.maxZoom == maxZoom &&
      other.scrollStep == scrollStep &&
      other.overpull == overpull &&
      other.settle == settle &&
      other.settleCurve == settleCurve;

  @override
  int get hashCode =>
      Object.hash(minZoom, maxZoom, scrollStep, overpull, settle, settleCurve);
}
