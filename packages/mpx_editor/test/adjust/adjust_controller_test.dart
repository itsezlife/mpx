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

  group('the open section', () {
    test('is the first, then the one opened', () {
      final driver = on();
      expect(driver.state.section, AdjustSection.tools);

      driver.adjust.open(AdjustSection.curves);
      expect(driver.state.section, AdjustSection.curves);
      expect(driver.events, isEmpty);
    });

    test('never one that is not there, nor another during a drag', () {
      final driver = on(policy: AdjustPolicy.$Web);
      driver.adjust.open(AdjustSection.blur);
      expect(driver.state.section, AdjustSection.tools);

      final desktop = on()..down(200);
      desktop.adjust.open(AdjustSection.blur);
      expect(desktop.state.section, AdjustSection.tools);
      desktop.up();
      desktop.adjust
        ..open(AdjustSection.blur)
        ..policy = AdjustPolicy.$Web;
      expect(desktop.state.section, AdjustSection.tools);
    });
  });

  group('the blur', () {
    const intensity = AdjustSlider.blur();

    test('off and on again it is where it was', () {
      final driver = on();
      driver.adjust.pickBlur(RegionalBlurShape.linear);
      final moved = driver.state.blur!.copyWith(
        centerX: 0.2,
        angle: EditAngle.degrees(40),
      );
      driver.adjust.restore(AdjustPart(blur: moved));

      driver.adjust.pickBlur(null);
      expect(driver.state.part, isNull);
      expect(driver.state.blur, isNull);
      driver.adjust.pickBlur(RegionalBlurShape.radial);

      expect(
        driver.state.part?.blur,
        moved.copyWith(shape: RegionalBlurShape.radial),
      );
      expect(driver.steps, 3);
    });

    test('at 0 the part has none, but its shape stays picked', () {
      final driver = on();
      driver.adjust.pickBlur(RegionalBlurShape.radial);
      driver.drag(intensity, 100);

      expect(driver.state.part, isNull);
      expect(driver.state.blur?.shape, RegionalBlurShape.radial);

      driver.drag(intensity, 160);
      expect(driver.state.part?.blur?.intensity, 0.3);
    });

    test('picked at 0 it is seen again', () {
      final driver = on();
      driver.adjust.pickBlur(RegionalBlurShape.radial);
      driver.drag(intensity, 100);
      driver.adjust.pickBlur(RegionalBlurShape.linear);

      expect(driver.state.part?.blur?.intensity, 0.5);
    });

    test('its slider has nothing to hold without one', () {
      expect(on().down(100, on: intensity), isFalse);
    });

    test('a burst of picks is one step', () {
      final driver = on();
      for (var tap = 0; tap < 5; tap++) {
        driver.adjust.pickBlur(RegionalBlurShape.radial);
      }
      expect(driver.steps, 1);
    });
  });

  group('the curves', () {
    test('a level goes to the open channel, as one step', () {
      final driver = on();
      driver.adjust
        ..pickChannel(CurveChannel.green)
        ..setLevel(ToneLevel.shadows, 0.4);

      expect(
        driver.state.part?.curves,
        ToneCurves(green: ToneCurve(const [0, 0.4, 0.5, 0.75, 1])),
      );
      expect(driver.steps, 1);
    });

    test('a double tap takes back the open channel alone', () {
      final driver = on(policy: _policy.copyWith(doubleTapResets: true));
      driver.adjust
        ..setLevel(ToneLevel.blacks, 0.4)
        ..pickChannel(CurveChannel.red)
        ..setLevel(ToneLevel.blacks, 0.2);
      for (var tap = 0; tap < 4; tap++) {
        driver.adjust.doubleTapCurve();
      }

      expect(
        driver.state.part?.curves,
        ToneCurves(all: ToneCurve(const [0.4, 0.25, 0.5, 0.75, 1])),
      );
      expect(driver.steps, 3);
    });

    test('not drawn, they are not set', () {
      final driver = AdjustDriver(
        _policy,
        support: const AdjustSupport(tools: {AdjustTool.fade}),
      );
      addTearDown(driver.adjust.dispose);
      driver.adjust.setLevel(ToneLevel.blacks, 1);

      expect(driver.state.part, isNull);
    });
  });

  group('what is not drawn is not offered', () {
    test('skin: only with a face, which may come late or go', () {
      final driver = on();
      const skin = AdjustSlider.tool(AdjustTool.skin);

      expect(driver.adjust.tools, isNot(contains(AdjustTool.skin)));
      driver.adjust.setValue(AdjustTool.skin, 1);
      expect(driver.down(100, on: skin), isFalse);
      expect(driver.state.part, isNull);

      var told = 0;
      driver.adjust
        ..addListener(() => told++)
        ..hasFace = true
        ..hasFace = true;
      expect(told, 1, reason: 'the list is built again, once');
      expect(driver.adjust.tools, contains(AdjustTool.skin));
      driver.adjust.setValue(AdjustTool.skin, 1);
      expect(driver.state.part?.valueOf(AdjustTool.skin), 1);

      driver.adjust.hasFace = false;
      expect(driver.state.part?.valueOf(AdjustTool.skin), 1, reason: 'kept');
    });

    test('of a video: grain too', () {
      final driver = AdjustDriver(
        _policy,
        support: AdjustReach.of(EditSourceKind.video),
      );
      addTearDown(driver.adjust.dispose);

      driver.adjust
        ..hasFace = true
        ..pickBlur(RegionalBlurShape.radial);
      for (final tool in const [
        AdjustTool.grain,
        AdjustTool.sharpen,
        AdjustTool.enhance,
        AdjustTool.skin,
      ]) {
        expect(driver.adjust.tools, isNot(contains(tool)));
      }
      expect(driver.adjust.sections, const [
        {AdjustSection.tools},
        {AdjustSection.tints},
        {AdjustSection.curves},
      ]);
      expect(driver.state.blur, isNull);
      expect(
        driver.down(100, on: const AdjustSlider.tool(AdjustTool.grain)),
        isFalse,
      );
    });

    test('enhance: for a photo under every preset, for a video under none', () {
      for (final policy in const [
        AdjustPolicy.$Android,
        AdjustPolicy.$IOS,
        AdjustPolicy.$Desktop,
        AdjustPolicy.$Web,
      ]) {
        for (final (kind, offered) in const [
          (EditSourceKind.photo, true),
          (EditSourceKind.video, false),
          (EditSourceKind.animation, false),
        ]) {
          final driver = AdjustDriver(policy, support: AdjustReach.of(kind));
          addTearDown(driver.adjust.dispose);
          driver.adjust.setValue(AdjustTool.enhance, 1);

          expect(
            driver.adjust.tools.contains(AdjustTool.enhance),
            offered,
            reason: '$kind',
          );
          expect(driver.state.part, offered ? isNotNull : isNull);
        }
      }
    });

    test('a part that has it already keeps it', () {
      final part = AdjustPart(values: const {AdjustTool.sharpen: 0.5});
      final driver = on(part: part);
      driver.adjust.setValue(AdjustTool.exposure, 0.5);

      expect(driver.state.part, part.withValue(AdjustTool.exposure, 0.5));
    });
  });
}
