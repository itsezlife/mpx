import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'adjust_driver.dart';

const _shadows = AdjustTintRange.shadows;
const _exposure = AdjustDriver.exposure;

// Without timers: what lasts is the behaviour table's.
final _policy = AdjustPolicy.$Desktop.copyWith(readout: () => null);

AdjustPart _exposed(double value) =>
    AdjustPart(values: {AdjustTool.exposure: value});

void main() {
  AdjustDriver on({AdjustPart? part, AdjustPolicy? policy}) {
    final driver = AdjustDriver(policy ?? _policy, part: part);
    addTearDown(driver.adjust.dispose);
    return driver;
  }

  group('a drag', () {
    test('changes the value with every move, and is one step', () {
      final driver = on();
      final seen = <double>[];
      driver.adjust.addListener(
        () => seen.add(driver.state.valueOf(_exposure)),
      );

      driver.down(200);
      for (var position = 201; position <= 220; position++) {
        driver.move(position.toDouble());
      }
      expect(driver.steps, 0);
      expect(driver.state.phase, const AdjustPhase$Sliding(_exposure));
      expect(driver.state.isReady, isFalse);
      driver.up();

      expect(seen.toSet(), {
        for (var step = 0; step <= 20; step++) closeTo(step / 100, 1e-9),
      });
      expect(driver.events, [AdjustEvent$Step(_exposed(0.2))]);
      expect(driver.state.isReady, isTrue);
    });

    test('back where it began is no step', () {
      final driver = on(part: _exposed(0.5))
        ..down(250)
        ..move(280)
        ..move(250)
        ..up();

      expect(driver.events, isEmpty);
    });

    test('to the default leaves no part; the threshold is 0.005', () {
      final driver = on(policy: _policy.copyWith(scale: const AdjustScale()))
        ..down(200)
        ..move(200.4);
      expect(driver.state.part, isNull);

      driver.move(200.6);
      expect(driver.state.part, _exposed(0.006));

      driver
        ..move(200)
        ..up();
      expect(driver.state.part, isNull);
      expect(driver.events, isEmpty);
    });

    test('taken away: the value from before it, and no step', () {
      final driver = on(part: _exposed(0.5))
        ..down(250)
        ..move(300);
      driver.adjust.pointerCancel(1);

      expect(driver.state.part, _exposed(0.5));
      expect(driver.state.isReady, isTrue);
      expect(driver.events, isEmpty);
    });
  });

  group('one pointer holds one thing', () {
    test('a second one is not taken, and its moves are not heard', () {
      final driver = on()
        ..down(200)
        ..move(250);

      expect(driver.down(150, on: AdjustDriver.fade, pointer: 2), isFalse);
      expect(driver.adjust.pictureDown(3), isFalse);
      driver
        ..move(100, pointer: 2)
        ..up(pointer: 2)
        ..up(pointer: 3);

      expect(driver.state.phase, const AdjustPhase$Sliding(_exposure));
      expect(driver.state.part, _exposed(0.5));
      driver.up();
      expect(driver.steps, 1);
    });

    test('commands meanwhile are dropped, however many', () {
      final driver = on(part: _exposed(0.5));
      final part = driver.state.part;
      for (final hold in [
        () => driver.down(250),
        () => driver.adjust.pictureDown(1),
      ]) {
        expect(hold(), isTrue);
        for (var tap = 0; tap < 5; tap++) {
          driver.adjust
            ..reset()
            ..setValue(AdjustTool.fade, 1)
            ..pickTint(_shadows, AdjustDriver.red)
            ..doubleTap(_exposure);
        }
        expect(driver.state.part, part);
        driver.up();
      }
      expect(driver.events, isEmpty);
    });

    test('a slider is not taken while the picture is compared', () {
      final driver = on(part: _exposed(0.5));
      driver.adjust.pictureDown(1);

      expect(driver.down(250, pointer: 2), isFalse);
      expect(driver.state.shown, isNull);
      expect(driver.state.part, _exposed(0.5));
    });
  });

  group('commands', () {
    test('a burst of resets is one step', () {
      final driver = on(part: _exposed(0.5));
      for (var tap = 0; tap < 5; tap++) {
        driver.adjust.reset();
      }

      expect(driver.state.part, isNull);
      expect(driver.events, const [AdjustEvent$Step(null)]);
    });

    test('a value past the range is held, and an equal one is no step', () {
      final driver = on();
      driver.adjust
        ..setValue(AdjustTool.exposure, 7)
        ..setValue(AdjustTool.exposure, 1);

      expect(driver.events, [AdjustEvent$Step(_exposed(1))]);
    });

    test('restore takes a part at once, without a step', () {
      final driver = on()
        ..down(200)
        ..move(250);
      driver.adjust.restore(_exposed(-0.5));
      driver.move(300);

      expect(driver.state.part, _exposed(-0.5));
      expect(driver.state.isReady, isTrue);
      expect(driver.events, isEmpty);

      driver.adjust.setValue(AdjustTool.exposure, -0.5);
      expect(driver.events, isEmpty, reason: 'nothing new since');
    });

    test('another policy ends the drag, as a release would', () {
      final driver = on()
        ..down(200)
        ..move(250);
      driver.adjust.policy = AdjustPolicy.$Web;

      expect(driver.state.isReady, isTrue);
      expect(driver.steps, 1);
    });
  });

  group('tints', () {
    AdjustTint? tint(AdjustDriver driver) => driver.state.part?.tints[_shadows];

    test('another colour keeps the intensity; none takes the tint away', () {
      final driver = on();
      driver.adjust.pickTint(_shadows, AdjustDriver.red);
      driver.drag(AdjustDriver.shadowsTint, 160);
      driver.adjust.pickTint(_shadows, AdjustDriver.blue);

      expect(tint(driver), AdjustTint(AdjustDriver.blue, intensity: 0.3));
      driver.adjust.pickTint(_shadows, null);
      expect(driver.state.part, isNull);
      expect(driver.steps, 4);
    });

    test('at 0 the part has no tint, but the colour stays picked', () {
      final driver = on();
      driver.adjust.pickTint(_shadows, AdjustDriver.red);
      driver.drag(AdjustDriver.shadowsTint, 100);

      expect(driver.state.part, isNull);
      expect(driver.state.tints[_shadows]?.color, AdjustDriver.red);

      driver.drag(AdjustDriver.shadowsTint, 140);
      expect(tint(driver), AdjustTint(AdjustDriver.red, intensity: 0.2));
    });

    test('without a colour the intensity has nothing to hold', () {
      expect(on().down(100, on: AdjustDriver.shadowsTint), isFalse);
    });
  });

  group('what is not drawn is not offered', () {
    test('of a photo: the tools with a pass of their own', () {
      final driver = on();

      expect(driver.adjust.tools, isNot(contains(AdjustTool.sharpen)));
      expect(driver.adjust.sections, const [
        {AdjustSection.tools},
        {AdjustSection.tints},
      ]);
      driver.adjust.setValue(AdjustTool.sharpen, 1);
      expect(driver.state.part, isNull);
    });

    test('of a video: grain too', () {
      final driver = AdjustDriver(
        _policy,
        support: AdjustReach.of(EditSourceKind.video),
      );
      addTearDown(driver.adjust.dispose);

      expect(driver.adjust.tools, isNot(contains(AdjustTool.grain)));
      expect(
        driver.down(100, on: const AdjustSlider.tool(AdjustTool.grain)),
        isFalse,
      );
    });

    test('a part that has it already keeps it', () {
      final part = AdjustPart(values: const {AdjustTool.sharpen: 0.5});
      final driver = on(part: part);
      driver.adjust.setValue(AdjustTool.exposure, 0.5);

      expect(driver.state.part, part.withValue(AdjustTool.exposure, 0.5));
    });
  });
}
