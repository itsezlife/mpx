import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

/// 40 x 30 pixels, each its own colour: red counts across, green down.
final _samples = ColorSamples(
  width: 40,
  height: 30,
  rgba: Uint8List.fromList([
    for (var y = 0; y < 30; y++)
      for (var x = 0; x < 40; x++) ...[x, y, 0, 255],
  ]),
);

EditColor _pixel(int x, int y) => EditColor(0xFF000000 | x << 16 | y << 8);

void main() {
  late List<EditColor?> taken;
  late EyedropperController dropper;

  setUp(() => taken = []);

  EyedropperController open([
    EyedropperManner manner = EyedropperManner.underFinger,
  ]) {
    dropper = EyedropperController(
      samples: _samples,
      size: const Size(400, 300),
      manner: manner,
      onDone: taken.add,
    );
    addTearDown(dropper.dispose);
    return dropper;
  }

  test('starts in the middle, follows the finger, and takes the pixel under '
      'it when it lifts', () {
    open();
    expect(dropper.value.color, _pixel(20, 15));
    dropper
      ..pointerDown(1, const Offset(105, 55))
      ..pointerMove(1, const Offset(215, 95));
    expect(dropper.value.position, const Offset(215, 95));
    expect(taken, isEmpty);

    dropper.pointerUp(1);
    expect(taken, [_pixel(21, 9)]);
  });

  test('beside a finger the loupe goes as far as the finger, and a mouse has '
      'it under it all the same', () {
    open(EyedropperManner.besideFinger)
      ..pointerDown(1, const Offset(10, 10))
      ..pointerMove(1, const Offset(30, 0));
    expect(dropper.value.position, const Offset(220, 140));

    open(EyedropperManner.besideFinger)
      ..hover(const Offset(20, 30))
      ..pointerDown(1, const Offset(25, 30), kind: PointerDeviceKind.mouse);
    expect(dropper.value.position, const Offset(25, 30));
  });

  test('past the edge the last pixel counts', () {
    open()
      ..pointerDown(1, const Offset(900, 900))
      ..pointerUp(1);
    expect(taken, [_pixel(39, 29)]);
  });

  test('a finger taken away takes no colour', () {
    open()
      ..pointerDown(1, const Offset(100, 50))
      ..pointerCancel(1);
    expect(taken, [null]);
  });

  test('one finger counts, and one colour is taken', () {
    open()
      ..pointerDown(1, const Offset(100, 50))
      ..pointerDown(2, const Offset(300, 200))
      ..pointerMove(2, const Offset(310, 200))
      ..pointerUp(2);
    expect(taken, isEmpty);
    dropper
      ..pointerUp(1)
      ..pointerDown(3, const Offset(300, 200))
      ..pointerUp(3)
      ..cancel();
    expect(taken, [_pixel(10, 5)]);
  });

  test('what is seen through is read over black', () {
    final samples = ColorSamples(
      width: 1,
      height: 1,
      rgba: Uint8List.fromList(const [64, 0, 0, 64]),
    );
    expect(samples.at(0, 0), const EditColor(0xFF400000));
  });

  test('the loupe is beside the finger on iOS only', () {
    for (final platform in EditPlatform.values) {
      expect(
        EyedropperManner.forEnvironment(
          EditEnvironment(
            platform: platform,
            width: EditWidthClass.narrow,
            input: EditInputClass.touch,
          ),
        ),
        platform == EditPlatform.iOS
            ? EyedropperManner.besideFinger
            : EyedropperManner.underFinger,
      );
    }
  });

  group('the widget', () {
    Future<void> show(
      WidgetTester tester, {
      Size size = const Size(400, 300),
    }) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: size,
            child: Eyedropper(samples: _samples, onDone: taken.add),
          ),
        ),
      ),
    );

    testWidgets('takes the colour under a finger', (tester) async {
      await show(tester);
      await tester.pumpAndSettle();
      final finger = await tester.startGesture(const Offset(105, 55));
      await finger.moveTo(const Offset(215, 95));
      await tester.pump();
      expect(taken, isEmpty);
      await finger.up();

      expect(taken, [_pixel(21, 9)]);
    });

    testWidgets('gives up when what is under it changes its size', (
      tester,
    ) async {
      await show(tester);
      await show(tester, size: const Size(300, 300));
      await tester.pump();

      expect(taken, [null]);
    });
  });
}
