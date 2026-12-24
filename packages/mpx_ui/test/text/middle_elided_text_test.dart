import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_ui/mpx_ui.dart';

// The test font draws every glyph as a square of the font size.
const _style = TextStyle(fontSize: 10);

String _elide(String text, double width, {int lines = 1}) =>
    MiddleElidedText.elide(
      text,
      style: _style,
      maxWidth: width,
      maxLines: lines,
      textDirection: TextDirection.ltr,
    ).$1;

void main() {
  test('a text that fits is not cut', () {
    expect(
      MiddleElidedText.elide(
        'a.pdf',
        style: _style,
        maxWidth: 50,
        maxLines: 1,
        textDirection: TextDirection.ltr,
      ),
      ('a.pdf', false),
    );
  });

  test('a longer one keeps its start and its end', () {
    expect(_elide('quarterly-report.pdf', 90), 'quar….pdf');
    expect(_elide('quarterly-report.pdf', 100), 'quart….pdf');
  });

  test('no emoji or combined letter is split', () {
    const family = '👩‍👩‍👧';
    for (var width = 40.0; width < 140; width += 10) {
      final pieces = _elide(family * 5, width).characters.toList();
      expect(pieces.toSet(), {family, '…'}, reason: '$width');
    }
  });

  test('no room at all leaves the mark alone', () {
    expect(_elide('report.pdf', 5), '…');
  });

  test('a text scaler counts in the cut', () {
    final (shown, cut) = MiddleElidedText.elide(
      'report.pdf',
      style: _style,
      maxWidth: 100,
      maxLines: 1,
      textDirection: TextDirection.ltr,
      textScaler: const TextScaler.linear(2),
    );
    expect((shown, cut), ('re…df', true));
  });

  Widget host(double width, Widget child, {TextScaler? scaler}) => MediaQuery(
    data: MediaQueryData(textScaler: scaler ?? TextScaler.noScaling),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: DefaultTextStyle(
        style: _style.copyWith(fontFamily: 'Host'),
        child: Center(
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  );

  testWidgets('draws the cut text over the ambient style', (tester) async {
    await tester.pumpWidget(
      host(
        90,
        const MiddleElidedText(
          'quarterly-report.pdf',
          style: TextStyle(color: Color(0xFF112233)),
        ),
      ),
    );
    final span = tester.widget<RichText>(find.byType(RichText)).text;
    expect(span.toPlainText(), 'quar….pdf');
    expect(span.style?.fontFamily, 'Host');
    expect(span.style?.color, const Color(0xFF112233));
  });

  testWidgets('the ambient scaler counts unless one is given', (tester) async {
    const scaler = TextScaler.linear(2);
    await tester.pumpWidget(
      host(100, const MiddleElidedText('report.pdf'), scaler: scaler),
    );
    expect(find.text('re…df'), findsOneWidget);
    await tester.pumpWidget(
      host(
        100,
        const MiddleElidedText('report.pdf', textScaler: TextScaler.noScaling),
        scaler: scaler,
      ),
    );
    expect(find.text('report.pdf'), findsOneWidget);
  });

  testWidgets('only a cut text goes through the host\'s wrapper', (
    tester,
  ) async {
    Widget text(String name) => MiddleElidedText(
      name,
      cutBuilder: (context, child) =>
          KeyedSubtree(key: const ValueKey('cut'), child: child),
    );
    await tester.pumpWidget(host(50, text('a.pdf')));
    expect(find.byKey(const ValueKey('cut')), findsNothing);
    await tester.pumpWidget(host(50, text('report.pdf')));
    expect(find.byKey(const ValueKey('cut')), findsOneWidget);
  });
}
