import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../render_fixtures.dart';
import 'entity_text_parity.dart';

/// Real letters, with kerning and widths of their own; the test font has
/// neither. What they lack is drawn in the test font.
const _typefaces = EntityTypefaces({
  TypefaceKey('default'): EntityTypeface(families: ['Parity Roboto']),
  TypefaceKey('italic'): EntityTypeface(
    families: ['Parity Roboto'],
    isItalic: true,
  ),
  TypefaceKey('condensed'): EntityTypeface(
    families: ['Parity Condensed'],
    weight: FontWeight.w700,
  ),
  TypefaceKey('system'): EntityTypeface(),
});

Future<void> _loadFonts() async {
  final fonts =
      '${Platform.environment['FLUTTER_ROOT']}'
      '/bin/cache/artifacts/material_fonts';
  for (final (family, files) in [
    ('Parity Roboto', ['Roboto-Medium', 'Roboto-MediumItalic']),
    ('Parity Condensed', ['RobotoCondensed-Bold']),
  ]) {
    final loader = FontLoader(family);
    for (final file in files) {
      final bytes = File('$fonts/$file.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('the field breaks lines and places letters as the render does', (
    tester,
  ) async {
    final wrong = <String>[];
    for (final parity in EntityTextParity.cases(
      count: 420,
      typefaces: [for (final key in _typefaces.all.keys) key.value],
    )) {
      final entities = await EntityTextParity.show(
        tester,
        parity,
        typefaces: _typefaces,
      );
      final difference = EntityTextParity.difference(
        tester,
        parity,
        typefaces: _typefaces,
      );
      if (difference != null) wrong.add('$parity: $difference');
      await tester.pumpWidget(const SizedBox.shrink());
      entities.dispose();
    }
    expect(wrong, isEmpty);
  });

  testWidgets('the field looks as the still at 2560', (tester) async {
    for (final parity in [
      for (final style in EntityTextStyle.values)
        ParityCase(
          name: 'latin',
          text: EntityTextParity.texts['latin']!,
          style: style,
          align: EntityTextAlign.values[style.index % 3],
        ),
      ParityCase(
        name: 'turned',
        text: EntityTextParity.texts['mixed']!,
        degrees: 30,
        scale: 0.6,
        settings: EntityTextParity.settings[1],
      ),
      ParityCase(
        name: 'arabic',
        text: EntityTextParity.texts['arabic']!,
        align: EntityTextAlign.start,
        settings: EntityTextParity.settings.last,
      ),
    ]) {
      final (:different, :inked) = await EntityTextParity.pixels(
        tester,
        parity,
        typefaces: _typefaces,
      );
      printOnFailure('$different of $inked');
      expect(inked, greaterThan(0.01), reason: '$parity');
      expect(different, lessThan(inked / 100), reason: '$parity');
    }
  });

  testWidgets('a picture inside a text takes the same place in both', (
    tester,
  ) async {
    final parity = ParityCase(
      name: 'pictures',
      text: 'Hi (smile) and more (cat)(cat) of it all on several lines',
      pictures: [
        for (final (start, end, key) in [
          (3, 10, 'smile'),
          (20, 25, 'cat'),
          (25, 30, 'cat'),
        ])
          InlinePicture(start: start, end: end, content: HostContentKey(key)),
      ],
    );
    final host = RenderContent(
      typefaces: _typefaces,
      entityPicture: (key, maxSide) async => RenderFixtures.quarters(),
    );
    final entities = await EntityTextParity.show(
      tester,
      parity,
      typefaces: _typefaces,
      content: host,
    );
    expect(
      EntityTextParity.difference(tester, parity, typefaces: _typefaces),
      isNull,
    );
    entities.dispose();

    final (:different, :inked) = await EntityTextParity.pixels(
      tester,
      parity,
      typefaces: _typefaces,
      content: host,
    );
    expect(different, lessThan(inked / 100));
  });

  testWidgets('the comparison sees a word on another line', (tester) async {
    final parity = ParityCase(
      name: 'latin',
      text: EntityTextParity.texts['latin']!,
      style: EntityTextStyle.plain,
    );
    final (:different, :inked) = await EntityTextParity.pixels(
      tester,
      parity,
      typefaces: _typefaces,
      drawn: parity.entity.copyWith(maxWidth: 3400),
    );
    expect(different, greaterThan(inked / 10));
  });
}
