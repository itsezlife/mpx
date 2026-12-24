import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'adjust_driver.dart';

/// The platforms of the behaviour table, a column each.
enum _On {
  android(AdjustPolicy.$Android),
  iOS(AdjustPolicy.$IOS),
  desktop(AdjustPolicy.$Desktop),
  web(AdjustPolicy.$Web);

  const _On(this.policy);

  final AdjustPolicy policy;
}

/// One row: what a trigger gives on each platform.
void _row<T>(
  String trigger, {
  required T android,
  required T iOS,
  required T desktop,
  required T web,
  required FutureOr<T> Function(AdjustDriver driver, WidgetTester time) read,
  AdjustSupport support = AdjustReach.still,
}) {
  final expected = {
    _On.android: android,
    _On.iOS: iOS,
    _On.desktop: desktop,
    _On.web: web,
  };
  for (final MapEntry(key: platform, :value) in expected.entries) {
    testWidgets('$trigger: ${platform.name}', (time) async {
      final driver = AdjustDriver(platform.policy, support: support);
      driver.adjust.hasFace = true;
      expect(await read(driver, time), value);
      driver.adjust.dispose();
    });
  }
}

/// A row whose trigger is on the picture, with [section] open.
void _canvasRow<T>(
  String trigger,
  AdjustSection section, {
  required T android,
  required T iOS,
  required T desktop,
  required T web,
  required T Function(AdjustCanvasDriver driver) read,
}) {
  final expected = {
    _On.android: android,
    _On.iOS: iOS,
    _On.desktop: desktop,
    _On.web: web,
  };
  for (final MapEntry(key: platform, :value) in expected.entries) {
    test('$trigger: ${platform.name}', () {
      final driver = AdjustCanvasDriver(platform.policy, section: section);
      addTearDown(driver.dispose);
      final got = read(driver);
      expect(got, value is double ? closeTo(value, 1e-4) : value);
    });
  }
}

const _exposure = AdjustDriver.exposure;

void main() {
  const tools = AdjustSection.tools;
  const tints = AdjustSection.tints;
  const blur = AdjustSection.blur;
  const curves = AdjustSection.curves;

  _row(
    'the sections, when everything is drawn',
    android: const [
      {tools, tints},
      {blur},
      {curves},
    ],
    iOS: const [
      {tools},
      {tints},
      {blur},
      {curves},
    ],
    desktop: const [
      {tools},
      {tints},
      {blur},
      {curves},
    ],
    web: const [
      {tools},
    ],
    read: (driver, _) => driver.adjust.sections,
  );

  _row(
    'tools not listed, when everything is drawn',
    android: const <AdjustTool>{},
    iOS: const <AdjustTool>{},
    desktop: const <AdjustTool>{},
    web: const {AdjustTool.skin},
    read: (driver, _) =>
        AdjustTool.values.toSet().difference(driver.adjust.tools.toSet()),
  );

  _row(
    'skin is listed without a face, and with one',
    android: const (false, true),
    iOS: const (false, true),
    desktop: const (false, true),
    web: const (false, false),
    read: (driver, _) {
      bool isListed() => driver.adjust.tools.contains(AdjustTool.skin);
      driver.adjust.hasFace = false;
      final without = isListed();
      driver.adjust.hasFace = true;
      return (without, isListed());
    },
  );

  _row(
    'the numbers of full exposure and full fade',
    android: const (-100, 100),
    iOS: const (-100, 100),
    desktop: const (-100, 100),
    web: const (-50, 100),
    read: (driver, _) {
      driver
        ..drag(_exposure, 0)
        ..drag(AdjustDriver.fade, 400);
      return (
        driver.adjust.numberOf(_exposure),
        driver.adjust.numberOf(AdjustDriver.fade),
      );
    },
  );

  _row(
    'half of exposure stored, by the number shown',
    android: 50,
    iOS: 50,
    desktop: 50,
    web: 25,
    read: (driver, _) {
      driver.adjust.setValue(AdjustTool.exposure, 0.5);
      return driver.adjust.numberOf(_exposure);
    },
  );

  _row(
    'a drag of a third of a way stops at whole numbers, or anywhere',
    android: 0.33,
    iOS: closeTo(0.2589, 1e-4),
    desktop: 0.33,
    web: 0.34,
    read: (driver, _) {
      driver.drag(_exposure, 233.3);
      return driver.state.valueOf(_exposure);
    },
  );

  _row(
    'a finger beside the thumb takes the slider, and where the thumb goes',
    // 0 stands at 200; the finger comes down at 260.
    android: const (false, 200),
    iOS: const (true, 200),
    desktop: const (true, 260),
    web: const (true, 260),
    read: (driver, _) => (driver.down(260), driver.thumb(_exposure).round()),
  );

  _row(
    'a finger on the thumb, off its centre, does not move it',
    android: const (true, 200),
    iOS: const (true, 200),
    desktop: const (true, 200),
    web: const (true, 200),
    read: (driver, _) => (driver.down(208), driver.thumb(_exposure).round()),
  );

  _row(
    'how far beside its centre the thumb is held',
    android: 22,
    iOS: 100,
    desktop: 100,
    web: 100,
    read: (driver, _) {
      var way = 0;
      while (way < 100 && driver.down(200.0 + way + 1)) {
        driver.adjust.pointerCancel(1);
        way++;
      }
      return way;
    },
  );

  _row(
    'the positions around the middle that give 0',
    android: 1,
    iOS: 21,
    desktop: 1,
    web: 1,
    read: (driver, _) {
      driver
        ..down(200)
        ..move(300);
      var count = 0;
      for (var position = 160; position <= 240; position++) {
        driver.move(position.toDouble());
        if (driver.state.valueOf(_exposure) == 0) count++;
      }
      return count;
    },
  );

  _row(
    'notches on the way up to the end and back to 0',
    android: const <AdjustEvent>[],
    iOS: const [
      AdjustEvent$Notch(isEnd: true),
      AdjustEvent$Notch(isEnd: false),
    ],
    desktop: const <AdjustEvent>[],
    web: const <AdjustEvent>[],
    read: (driver, _) {
      driver
        ..down(200)
        ..move(250)
        ..move(300)
        ..move(320)
        ..move(250)
        ..move(200);
      return driver.events;
    },
  );

  _row(
    'a double tap on a slider',
    android: 0.5,
    iOS: 0,
    desktop: 0.5,
    web: 0.5,
    read: (driver, _) {
      driver.adjust
        ..setValue(AdjustTool.exposure, 0.5)
        ..doubleTap(_exposure);
      return driver.state.valueOf(_exposure);
    },
  );

  _row(
    'how long after a change the number stands for the name, in ms',
    android: 1000,
    iOS: 0,
    desktop: 0,
    web: 0,
    read: (driver, time) =>
        _lasting(driver, time, () => driver.state.readout == _exposure),
  );

  _row(
    'how long after a change the overlays are hidden, in ms',
    android: 0,
    iOS: 0,
    desktop: 0,
    web: 800,
    read: (driver, time) =>
        _lasting(driver, time, () => driver.state.overlaysHidden),
  );

  _row(
    'holding the picture shows the original until release',
    android: const (true, false, true),
    iOS: const (true, false, true),
    desktop: const (true, false, true),
    web: const (false, true, true),
    read: (driver, _) {
      driver.adjust.setValue(AdjustTool.exposure, 0.5);
      final taken = driver.adjust.pictureDown(1);
      final coloured = driver.state.shown != null;
      driver.up();
      return (taken, coloured, driver.state.shown != null);
    },
  );

  _row(
    'the intensity of a picked tint, and whether it has a slider',
    android: const (0.5, false),
    iOS: const (0.5, true),
    desktop: const (0.5, true),
    web: const (0.5, false),
    read: (driver, _) {
      driver.adjust.pickTint(AdjustTintRange.shadows, AdjustDriver.red);
      return (
        driver.state.part!.tints[AdjustTintRange.shadows]!.intensity,
        driver.adjust.policy.hasTintIntensity,
      );
    },
  );

  _row(
    'a newly picked blur: where it begins, where it is whole, how strong',
    android: const (0.15, 0.35, 0.5),
    iOS: const (0.12, 0.24, 0.5),
    desktop: const (0.15, 0.35, 0.5),
    web: null,
    read: (driver, _) {
      driver.adjust.pickBlur(RegionalBlurShape.radial);
      return switch (driver.state.part?.blur) {
        final blur? => (blur.falloff, blur.size, blur.intensity),
        null => null,
      };
    },
  );

  _row(
    'whether the blur has a slider for its strength',
    android: false,
    iOS: true,
    desktop: true,
    web: false,
    read: (driver, _) => driver.adjust.policy.hasBlurIntensity,
  );

  _canvasRow(
    'a finger up by 24 on the curves: how much lighter the tone',
    AdjustSection.curves,
    android: 0.08,
    iOS: 0.03,
    desktop: 0.08,
    web: 0,
    read: (driver) {
      driver
        ..down(200, 200)
        ..move(200, 190)
        ..move(200, 176);
      final curves = driver.state.part?.curves ?? ToneCurves.linear;
      return curves.all.of(ToneLevel.midtones) - 0.5;
    },
  );

  _canvasRow(
    'a double tap on the curves',
    AdjustSection.curves,
    android: true,
    iOS: false,
    desktop: true,
    web: false,
    read: (driver) {
      driver.adjust
        ..setLevel(ToneLevel.midtones, 0.8)
        ..doubleTapCurve();
      return driver.state.part != null;
    },
  );

  _canvasRow(
    'a finger on the picture away from the blur: what it does',
    AdjustSection.blur,
    android: const AdjustPhase$Comparing(),
    iOS: const AdjustPhase$Comparing(),
    desktop: const AdjustPhase$Comparing(),
    web: const AdjustPhase$Idle(),
    read: (driver) {
      driver.adjust.pickBlur(RegionalBlurShape.radial);
      driver.down(5, 55);
      return driver.state.phase;
    },
  );

  test('the preset of an environment', () {
    AdjustPolicy policy(EditPlatform platform) => AdjustPolicy.forEnvironment(
      EditEnvironment(
        platform: platform,
        width: EditWidthClass.narrow,
        input: EditInputClass.touch,
      ),
    );

    expect(policy(EditPlatform.android), AdjustPolicy.$Android);
    expect(policy(EditPlatform.iOS), AdjustPolicy.$IOS);
    expect(policy(EditPlatform.macOS), AdjustPolicy.$Desktop);
    expect(policy(EditPlatform.desktop), AdjustPolicy.$Desktop);
    expect(policy(EditPlatform.web), AdjustPolicy.$Web);
  });
}

// Two changes half a second apart: the time counts from the last one.
Future<int> _lasting(
  AdjustDriver driver,
  WidgetTester time,
  ValueGetter<bool> isOn,
) async {
  driver
    ..down(200)
    ..move(240);
  await time.pump(const Duration(milliseconds: 500));
  driver.move(250);
  var lasted = 0;
  while (isOn() && lasted < 5000) {
    await time.pump(const Duration(milliseconds: 10));
    lasted += 10;
  }
  return lasted;
}
