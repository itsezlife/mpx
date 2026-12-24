import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// The colours and type of the edit surface and its bars, supplied by the
/// host from its own theme.
///
/// Styles merge over the surface's text root, so they need not name a font
/// family.
@immutable
final class EditorTokens {
  /// Creates tokens; the defaults are the preset look.
  const EditorTokens({
    this.background = const Color(0xFF000000),
    this.barFill = const Color(0xCC000000),
    this.barExtent = 48,
    this.foreground = const Color(0xFFFFFFFF),
    this.accent = const Color(0xFF1A9CFF),
    this.prompt = const Color(0xFF242426),
    this.barButton = const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
  });

  /// Behind the picture.
  final Color background;

  /// The fill of the bars.
  final Color barFill;

  /// The height of the bars.
  final double barExtent;

  /// Glyphs and words on the bars.
  final Color foreground;

  /// The button that accepts, a tool that is on, a tool with changes.
  final Color accent;

  /// The fill of prompts and notices.
  final Color prompt;

  /// The words on the bars' buttons; the colour is [foreground] or [accent].
  final TextStyle barButton;
}
