import 'package:flutter/widgets.dart';

/// A text of at most [maxLines] lines, cut in the middle when it is longer.
///
/// For a file name: its start and its extension both say what the file is,
/// so it is shortened between them, never at its end.
///
/// It measures the width it is given, so it takes part in no intrinsic
/// sizing (it is not for an `IntrinsicWidth` or a table cell sized by its
/// content).
class MiddleElidedText extends StatelessWidget {
  /// Draws [text].
  const MiddleElidedText(
    this.text, {
    this.style,
    this.textScaler,
    this.maxLines = 1,
    this.textAlign = TextAlign.start,
    this.cutBuilder,
    super.key,
  }) : assert(maxLines > 0, 'A text takes at least one line.');

  /// The whole text.
  final String text;

  /// Its style, merged over the ambient [DefaultTextStyle].
  final TextStyle? style;

  /// The scaler it is cut and drawn under; null for the ambient one. A host
  /// that measured the text itself passes the scaler it measured with.
  final TextScaler? textScaler;

  /// The lines it may take.
  final int maxLines;

  /// Its alignment in its box.
  final TextAlign textAlign;

  /// Wraps the text when it was cut, for a host that shows the whole of it
  /// another way (a tooltip); a text that fits is never wrapped.
  final Widget Function(BuildContext context, Widget child)? cutBuilder;

  static const String _mark = '…';

  /// [text] cut in the middle (`report-fi…nal.pdf`) so it fits [maxLines]
  /// lines [maxWidth] wide in [style], and whether it was cut.
  ///
  /// The cut is by grapheme: no emoji and no combined letter is split. With
  /// no room for a single one, the mark stands alone.
  static (String, bool) elide(
    String text, {
    required TextStyle style,
    required double maxWidth,
    required int maxLines,
    required TextDirection textDirection,
    TextScaler textScaler = TextScaler.noScaling,
    Locale? locale,
  }) {
    final painter = TextPainter(
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: maxLines,
      locale: locale,
    );
    bool fits(String candidate) {
      painter
        ..text = TextSpan(text: candidate, style: style)
        ..layout(maxWidth: maxWidth);
      return !painter.didExceedMaxLines && painter.width <= maxWidth;
    }

    try {
      if (fits(text)) return (text, false);
      final characters = text.characters.toList();
      String keep(int count) {
        final head = (count + 1) ~/ 2;
        final tail = count - head;
        return [
          ...characters.take(head),
          _mark,
          ...characters.skip(characters.length - tail),
        ].join();
      }

      var low = 0;
      var high = characters.length - 1;
      while (low < high) {
        final middle = (low + high + 1) ~/ 2;
        if (fits(keep(middle))) {
          low = middle;
        } else {
          high = middle - 1;
        }
      }
      return (keep(low), true);
    } finally {
      painter.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    // What Text will draw with: a cut measured in another style (without the
    // bold-text setting, say) would overflow or cut too early.
    var style = DefaultTextStyle.of(context).style.merge(this.style);
    if (MediaQuery.boldTextOf(context)) {
      style = style.merge(const TextStyle(fontWeight: FontWeight.bold));
    }
    final scaler = textScaler ?? MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final (shown, cut) = elide(
          text,
          style: style,
          maxWidth: constraints.maxWidth,
          maxLines: maxLines,
          textDirection: Directionality.of(context),
          textScaler: scaler,
          locale: Localizations.maybeLocaleOf(context),
        );
        final label = Text(
          shown,
          style: style,
          maxLines: maxLines,
          softWrap: maxLines > 1,
          overflow: TextOverflow.clip,
          textAlign: textAlign,
          textScaler: scaler,
        );
        return switch (cutBuilder) {
          final wrap? when cut => wrap(context, label),
          _ => label,
        };
      },
    );
  }
}
