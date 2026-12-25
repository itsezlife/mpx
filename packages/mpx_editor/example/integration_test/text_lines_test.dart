import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../../test/render/canvas/entity_text_parity.dart';

/// What the package's own test holds with two fonts, here with the device's:
/// its emoji, its scripts, its fallbacks.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the field breaks lines and places letters as the render does', (
    tester,
  ) async {
    const count = 2800;
    final wrong = <String>[];
    for (final parity in EntityTextParity.cases(
      count: count,
      typefaces: [for (final key in EntityTypefaces.system.all.keys) key.value],
    )) {
      final entities = await EntityTextParity.show(tester, parity);
      final difference = EntityTextParity.difference(tester, parity);
      if (difference != null) wrong.add('$parity: $difference');
      await tester.pumpWidget(const SizedBox.shrink());
      entities.dispose();
    }
    debugPrint('${wrong.length} of $count differ');
    expect(wrong, isEmpty);
  });

  testWidgets('the field looks as the still at 2560', (tester) async {
    final faces = [...EntityTypefaces.system.all.keys];
    for (final (i, MapEntry(key: name, value: text))
        in EntityTextParity.texts.entries.indexed) {
      final parity = ParityCase(
        name: name,
        text: text,
        typeface: faces[i % faces.length].value,
        style: EntityTextStyle.values[i % EntityTextStyle.values.length],
        align: EntityTextAlign.values[i % EntityTextAlign.values.length],
        settings:
            EntityTextParity.settings[i % EntityTextParity.settings.length],
      );
      final (:different, :inked) = await EntityTextParity.pixels(
        tester,
        parity,
      );
      debugPrint(
        '$name: ${(different / inked * 100).toStringAsFixed(3)} % of the ink',
      );
      expect(inked, greaterThan(0.005), reason: '$parity');
      expect(different, lessThan(inked / 100), reason: '$parity');
    }
  });

  testWidgets("a host's pictures in a row, and inside a text, are drawn", (
    tester,
  ) async {
    final host = RenderContent(
      entityPicture: (key, maxSide) async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(const Color(0xFF00FF00), BlendMode.src);
        final picture = recorder.endRecording();
        final image = picture.toImageSync(64, 64);
        picture.dispose();
        return HostPicture.still(image);
      },
    );
    final (:different, :inked) = await EntityTextParity.pixels(
      tester,
      ParityCase(
        name: 'pictures',
        text: 'a12345b',
        pictures: [
          for (var i = 1; i < 6; i++)
            InlinePicture(start: i, end: i + 1, content: HostContentKey('$i')),
        ],
      ),
      content: host,
    );
    expect(different, lessThan(inked / 100));
  });
}
