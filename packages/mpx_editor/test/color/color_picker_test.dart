import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

void main() {
  late ColorPickerController picker;

  setUp(() => picker = ColorPickerController(const EditColor(0xFF112233)));
  tearDown(() => picker.dispose());

  group('the table', () {
    test('has greys on top and every hue from dark to light', () {
      expect(ColorGrid.colorAt(0, 0), const EditColor(0xFFFFFFFF));
      expect(ColorGrid.colorAt(0, 11), const EditColor(0xFF000000));
      for (var column = 0; column < ColorGrid.columns; column++) {
        final brightness = [
          for (var row = 1; row < ColorGrid.rows; row++)
            ColorGrid.colorAt(row, column).brightness,
        ];
        expect(brightness, [...brightness]..sort(), reason: '$column');
      }
      expect(ColorGrid.colorAt(5, 1), const EditColor(0xFF0060FD));
    });

    test('finds every colour of it again, and no other', () {
      for (var row = 0; row < ColorGrid.rows; row++) {
        for (var column = 0; column < ColorGrid.columns; column++) {
          final color = ColorGrid.colorAt(row, column).withAlpha(90);
          final (row: foundRow, column: foundColumn) = ColorGrid.cellOf(color)!;
          expect(ColorGrid.colorAt(foundRow, foundColumn), color.opaque);
        }
      }
      expect(ColorGrid.cellOf(const EditColor(0xFF123457)), isNull);
    });

    test('is picked by place, and past its edge the last one counts', () {
      picker.pickGrid(const Offset(0.01, 0.01));
      expect(picker.value.color, const EditColor(0xFFFFFFFF));
      picker.pickGrid(const Offset(3, -1));
      expect(picker.value.color, const EditColor(0xFF000000));
      picker.pickGrid(const Offset(double.nan, 0));
      expect(picker.value.color, const EditColor(0xFF000000));
    });
  });

  group('the map', () {
    test('goes from white over the hue to black', () {
      for (final (place, color) in const [
        (Offset(0, 0.3), 0xFFFFFFFF),
        (Offset(0.5, 0), 0xFFFF0000),
        (Offset(0.5, 1 / 3), 0xFF00FF00),
        (Offset(0.5, 2 / 3), 0xFF0000FF),
        (Offset(1, 0.7), 0xFF000000),
        (Offset(0.11, 0), 0xFFFF8080),
      ]) {
        expect(ColorSpectrum.colorAt(place), EditColor(color));
      }
    });

    test('knows where a colour is', () {
      for (final color in const [
        0xFFFF0000,
        0xFF00FF00,
        0xFF0000FF,
        0xFFFF8080,
        0xFF008080,
        0xFFFFFFFF,
        0xFF000000,
      ]) {
        final place = ColorSpectrum.placeOf(EditColor(color));
        final found = ColorSpectrum.colorAt(place);
        for (final channel in ColorChannel.values) {
          expect(
            channel.of(found),
            closeTo(channel.of(EditColor(color)), 2),
            reason: color.toRadixString(16),
          );
        }
      }
    });

    test('its mark stays under the finger', () {
      picker.pickSpectrum(const Offset(0, 0.4));
      expect(picker.value.spot, const Offset(0, 0.4));
      // White has no hue; the mark must not jump to red.
      picker.setOpacity(0.5);
      expect(picker.value.spot, const Offset(0, 0.4));
      picker.setChannel(ColorChannel.red, 0);
      expect(picker.value.spot, isNot(const Offset(0, 0.4)));
    });
  });

  test('a channel is set alone, inside its range', () {
    picker
      ..setChannel(ColorChannel.green, 300)
      ..setChannel(ColorChannel.blue, -4);
    expect(picker.value.color, const EditColor(0xFF11FF00));
  });

  test('every way to pick keeps the opacity', () {
    picker.setOpacity(0.5);
    for (final pick in [
      () => picker.pickGrid(const Offset(0.5, 0.5)),
      () => picker.pickSpectrum(const Offset(0.5, 0.5)),
      () => picker.setChannel(ColorChannel.red, 7),
      () => picker.setHex('abcdef'),
      () => picker.setTab(ColorPickerTab.sliders),
    ]) {
      pick();
      expect(picker.value.color.alpha, 128);
    }
  });

  test('digits are three, six or eight', () {
    for (final (digits, color) in const [
      ('F80', 0xFFFF8800),
      ('#0a84ff', 0xFF0A84FF),
      ('800A84FF', 0x800A84FF),
    ]) {
      expect(picker.setHex(digits), isTrue);
      expect(picker.value.color, EditColor(color));
      picker.setOpacity(1);
    }
    final before = picker.value;
    for (final wrong in const ['', '#', '12', '1234', '12345', 'GGG', '-12']) {
      expect(picker.setHex(wrong), isFalse, reason: wrong);
    }
    expect(picker.value, before);

    expect(picker.value.hex, '0A84FF');
    picker.setOpacity(0.5);
    expect(picker.value.hex, '800A84FF');
  });
}
