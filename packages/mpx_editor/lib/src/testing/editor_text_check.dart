import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The check that a surface of the editor keeps its text root: pump it under
/// [unrooted], then call [expectRooted].
abstract final class EditorTextCheck {
  /// The style a Material app gives text outside any text root: what a
  /// route, an overlay or a popup shows when it drops its host's style.
  static const TextStyle fallback = TextStyle(
    color: Color(0xD0FF0000),
    fontFamily: 'monospace',
    fontSize: 48,
    fontWeight: FontWeight.w900,
    decoration: TextDecoration.underline,
    decorationColor: Color(0xFFFFFF00),
    decorationStyle: TextDecorationStyle.double,
    debugLabel: 'fallback style; consider putting your text in a Material',
  );

  /// [child] in a host that gave no text style.
  static Widget unrooted(Widget child) =>
      DefaultTextStyle(style: fallback, child: child);

  /// Fails when a text on screen, or below [within], is drawn in a fallback
  /// style: underlined, monospace, in the fallback red, or without a size.
  static void expectRooted(WidgetTester tester, {Finder? within}) {
    final paragraphs = within == null
        ? find.byType(RichText)
        : find.descendant(of: within, matching: find.byType(RichText));
    final failures = <String>[];
    for (final paragraph in tester.widgetList<RichText>(paragraphs)) {
      _visit(paragraph.text, const TextStyle(), failures);
    }
    if (failures.isNotEmpty) {
      fail('Text drawn in a fallback style:\n${failures.join('\n')}');
    }
  }

  static void _visit(
    InlineSpan span,
    TextStyle inherited,
    List<String> failures,
  ) {
    if (span is! TextSpan) return;
    final style = inherited.merge(span.style);
    if (span.text?.trim().isNotEmpty ?? false) {
      final decoration = style.decoration;
      final reasons = [
        if (decoration != null && decoration != TextDecoration.none)
          'decorated $decoration',
        if (style.fontFamily == 'monospace') 'monospace',
        if (style.color == fallback.color) 'fallback colour',
        if (style.fontSize == null) 'no size (no text root)',
      ];
      if (reasons.isNotEmpty) {
        failures.add('"${span.text}": ${reasons.join(', ')}');
      }
    }
    for (final child in span.children ?? const <InlineSpan>[]) {
      _visit(child, style, failures);
    }
  }
}
