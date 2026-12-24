import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';

/// The durations and curves of the editor's look.
///
/// Entering a tool is two movements, one after the other: the host's bars
/// leave ([bars]), then the picture moves into the tool's frame ([picture]).
/// Leaving is the same in reverse. A tool cannot be switched while either
/// runs.
@immutable
final class EditorMotion {
  /// Creates the motion; the defaults are the preset look.
  const EditorMotion({
    this.bars = const Duration(milliseconds: 200),
    this.picture = const Duration(milliseconds: 200),
    this.curve = Curves.easeInOutSine,
  });

  /// How long the bars take to come or go.
  final Duration bars;

  /// How long the picture takes to reach its new frame.
  final Duration picture;

  /// The curve of both.
  final Curve curve;

  /// The whole of entering or leaving a tool.
  Duration get modeSwitch => bars + picture;
}
