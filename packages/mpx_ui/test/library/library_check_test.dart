import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_ui/mpx_ui.dart';

const _android = LibraryCheckStyle.$Android;
const _ios = LibraryCheckStyle.$IOS;

Duration _ms(int ms) => Duration(milliseconds: ms);

void main() {
  group('LibraryCheckStyle', () {
    test(r'$Android', () {
      expect((_android.extent, _android.inset), (26, 5));
      expect(_android.idleRadius, 11);
      expect((_android.ringRadiusAt(3), _android.ringWidth), (10.5, 1.5));
      expect(_android.fillRadiusAt(3), 11.5);
      expect((_android.outlineRadius, _android.outlineWidth), (11.8, 1.5));
      expect(_android.ringShadow, 0);
      expect(_android.numberWeight, FontWeight.w500);
      expect(
        [
          for (final n in [7, 42, 100, 1000]) _android.numberSizeOf(n),
        ],
        [14, 14, 10, 8],
      );
    });

    test(r'$IOS: a physical pixel wider than its insets', () {
      expect((_ios.extent, _ios.inset), (29, 3));
      expect(_ios.idleRadius, 0);
      expect(_ios.ringWidth, 1.5);
      expect(_ios.ringRadiusAt(2), 12.25);
      expect(_ios.ringRadiusAt(3), closeTo(12.083, 0.001));
      expect(_ios.fillRadiusAt(2), 11.5);
      expect(_ios.fillRadiusAt(3), closeTo(11.333, 0.001));
      expect(_ios.ringShadow, 2.5);
      expect(
        [
          for (final n in [7, 42, 100, 1000]) _ios.numberSizeOf(n),
        ],
        [16, 15, 13, 13],
      );
      expect(_ios.pressScale, 0.85);
      expect((_ios.pressIn, _ios.pressOut), (_ms(150), _ms(250)));
    });
  });

  group('LibraryCheckMotion.sweep', () {
    const motion = LibraryCheckMotion.sweep();

    test('200 ms both ways, ease-out', () {
      expect(motion.durationOf(selected: true), _ms(200));
      expect(motion.durationOf(selected: false), _ms(200));
      final half = motion.frameAt(_ms(100), selected: true, from: 0);
      expect(half.progress, closeTo(0.6847, 0.002));
    });

    LibraryCheckFrame at(double progress) =>
        const LibraryCheckSweep(curve: Curves.linear).frameAt(
          Duration(microseconds: (progress * 200000).round()),
          selected: true,
          from: 0,
        );

    test('the disc fills inward in the first half', () {
      expect(at(0).hole, 1);
      expect(at(0.25).hole, 0.5);
      expect(at(0.5).hole, 0);
      expect(at(1).hole, 0);
    });

    test('the number widens in the second half', () {
      expect(at(0.5).numberScaleX, 0);
      expect(at(0.75).numberScaleX, 0.5);
      expect(at(1).numberScaleX, 1);
      expect(at(0.75).numberScaleY, 1);
      expect(at(0.75).numberOpacity, 1);
    });

    test('the outline sweeps all the way', () {
      expect(at(0.25).sweep, 0.25);
      expect(at(1).sweep, 1);
      expect(at(0.5).scale, 1);
    });

    test('a reverse starts where it stood', () {
      const linear = LibraryCheckSweep(curve: Curves.linear);
      expect(linear.frameAt(_ms(0), selected: false, from: .6).progress, .6);
      expect(
        linear.frameAt(_ms(100), selected: false, from: .6).progress,
        closeTo(.3, 1e-9),
      );
      expect(linear.frameAt(_ms(200), selected: false, from: .6).progress, 0);
    });
  });

  group('LibraryCheckMotion.pop', () {
    const motion = LibraryCheckMotion.pop();

    test('on: 1, 0.9, 1.1, 1 at 0, 80, 210 and 310 ms', () {
      LibraryCheckFrame at(int ms) =>
          motion.frameAt(_ms(ms), selected: true, from: 0);
      expect(motion.durationOf(selected: true), _ms(310));
      expect(at(0).scale, 1);
      expect(at(80).scale, closeTo(0.9, 1e-9));
      expect(at(210).scale, closeTo(1.1, 1e-9));
      expect(at(310).scale, closeTo(1, 1e-9));
      // The disc's sides close in from both ends: nothing until 1.35 of the
      // progress passes the half.
      expect(at(0).fillScale, 0);
      expect(at(20).fillScale, 0);
      expect(at(210).fillScale, 1);
      expect(at(0).numberOpacity, 0);
      expect(at(210).numberOpacity, 1);
    });

    test('off: 1, 0.9, 1 at 0, 80 and 210 ms, the disc gone by 150', () {
      LibraryCheckFrame at(int ms) =>
          motion.frameAt(_ms(ms), selected: false, from: 1);
      expect(motion.durationOf(selected: false), _ms(210));
      expect(at(80).scale, closeTo(0.9, 1e-9));
      expect(at(210).scale, closeTo(1, 1e-9));
      final mid = at(75);
      expect(mid.fillScale, closeTo(mid.progress, 1e-9));
      expect(mid.fillOpacity, closeTo(mid.progress, 1e-9));
      expect(mid.numberScaleX, closeTo(mid.progress, 1e-9));
      expect(mid.numberOpacity, closeTo(mid.progress * mid.progress, 1e-9));
      expect(at(150).progress, 0);
    });
  });

  testWidgets('the number stays until its way out ends', (tester) async {
    Future<void> show(int? order) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: LibraryCheck(
            style: _ios,
            tokens: const LibraryGridTokens(),
            order: order,
          ),
        ),
      ),
    );
    await show(3);
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.getSize(find.byType(LibraryCheck)), const Size.square(29));
    await show(null);
    await tester.pump(_ms(50));
    expect(find.text('3'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('3'), findsNothing);
  });
}
