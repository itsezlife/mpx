import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'adjust_driver.dart';

// The shorter side is 300: the edge begins 45 from the centre and ends 105.
final _radial = RegionalBlur(
  shape: RegionalBlurShape.radial,
  size: 0.35,
  falloff: 0.15,
  angle: EditAngle.zero,
  intensity: 0.5,
);
final _linear = _radial.copyWith(shape: RegionalBlurShape.linear);

void main() {
  AdjustCanvasDriver on({
    RegionalBlur? blur,
    AdjustSection section = AdjustSection.blur,
    AdjustPolicy policy = AdjustPolicy.$Android,
    CanvasView? view,
  }) {
    final driver = AdjustCanvasDriver(
      policy,
      part: AdjustPart(blur: blur),
      section: section,
      view: view,
    );
    addTearDown(driver.dispose);
    return driver;
  }

  group('the blur under a finger', () {
    test('near its centre it moves, without a jump, as one step', () {
      final driver = on(blur: _radial);

      expect(driver.down(210, 205), isTrue);
      expect(driver.blur, _radial, reason: 'not by the touch');
      expect(
        driver.state.phase,
        const AdjustPhase$Blurring(AdjustBlurHandle.center),
      );
      driver
        ..move(230, 205)
        ..move(250, 175);

      expect(driver.blur.centerX, closeTo(0.6, 1e-4));
      expect(driver.blur.centerY, closeTo(0.4, 1e-4));
      expect(driver.steps, 0);
      driver.up();
      expect(driver.steps, 1);
    });

    test('its centre stays in the picture', () {
      final driver = on(blur: _radial)
        ..down(200, 200)
        ..move(1000, -1000);

      expect((driver.blur.centerX, driver.blur.centerY), (1.0, 0.0));
    });

    test('at a line it moves that line, held off its middle', () {
      final driver = on(blur: _radial)
        ..down(200 + 100, 200)
        ..move(200 + 130, 200);
      expect(driver.blur.size, closeTo(0.45, 1e-4));
      expect(driver.blur.falloff, 0.15);

      final inner = on(blur: _radial)
        ..down(200, 200 + 50)
        ..move(200, 200 + 65);
      expect(inner.blur.falloff, closeTo(0.2, 1e-4));
      expect(inner.blur.size, 0.35);
    });

    test('the lines never cross', () {
      final inner = on(blur: _radial)
        ..down(200, 200 + 50)
        ..move(200, 200 + 290);
      expect(inner.blur.falloff, closeTo(0.33, 1e-4));
      expect(inner.blur.size, 0.35);

      final outer = on(blur: _radial)
        ..down(200 + 105, 200)
        ..move(200, 200);
      expect(outer.blur.size, closeTo(0.17, 1e-4));
      expect(outer.blur.falloff, 0.15);
    });

    test('the lines of a band are on both of its sides', () {
      final driver = on(blur: _linear)
        // Far along the band, on its outer line above the middle.
        ..down(20, 200 - 105)
        ..move(20, 200 - 120);

      expect(driver.blur.size, closeTo(0.4, 1e-4));
    });

    test('beside a band it turns it, by as much as the finger goes round', () {
      final driver = on(blur: _linear)
        // To the lower right of the centre, past the outer line.
        ..down(200 + 140, 200 + 140)
        ..move(200, 200 + 198);

      expect(
        driver.state.phase,
        const AdjustPhase$Blurring(AdjustBlurHandle.angle),
      );
      expect(driver.blur.angle.degrees, closeTo(45, 0.01));
    });

    test('on a mirrored picture everything follows the finger', () {
      final moved = on(blur: _radial, view: AdjustCanvasDriver.mirrored)
        ..down(200, 200)
        ..move(240, 200);
      expect(moved.blur.centerX, closeTo(0.4, 1e-4));
      expect(moved.blurScene.center, const Offset(240, 200));

      final turned = on(blur: _linear, view: AdjustCanvasDriver.mirrored)
        ..down(200 + 140, 200 + 140)
        ..move(200, 200 + 198);
      expect(turned.blur.angle.degrees, closeTo(-45, 0.01));
      // Along the band, as it is seen.
      final across = turned.blurScene.across;
      expect(across.dx.abs(), closeTo(across.dy.abs(), 1e-3));
      expect(across.dx * across.dy, lessThan(0));
    });

    test('taken away, it is where it was, and no step', () {
      final driver = on(blur: _radial)
        ..down(200, 200)
        ..move(250, 220);
      driver.canvas.pointerCancel(1);

      expect(driver.blur, _radial);
      expect(driver.events, isEmpty);
      expect(driver.state.isReady, isTrue);
    });
  });

  group('two fingers', () {
    test('size the region by their distance; a third is ignored', () {
      final driver = on(blur: _radial);

      expect(driver.down(10, 60), isTrue);
      expect(driver.state.phase, const AdjustPhase$Comparing());
      expect(driver.down(110, 60, pointer: 2), isTrue);
      expect(
        driver.state.phase,
        const AdjustPhase$Blurring(AdjustBlurHandle.size),
      );
      expect(driver.down(300, 300, pointer: 3), isTrue);
      driver
        ..move(160, 60, pointer: 2)
        ..move(0, 0, pointer: 3);

      expect(driver.blur.falloff, closeTo(0.225, 1e-4));
      expect(driver.blur.size, closeTo(0.525, 1e-4));
      expect(driver.steps, 0);
    });

    test('one leaves, and nothing jumps to the other', () {
      final driver = on(blur: _radial)
        ..down(10, 60)
        ..down(110, 60, pointer: 2)
        ..move(160, 60, pointer: 2);
      final sized = driver.blur;
      driver
        ..up()
        ..move(350, 200, pointer: 2);
      expect(driver.blur, sized);
      expect(driver.steps, 1);

      driver.up(pointer: 2);
      expect(driver.steps, 1);
      expect(driver.down(200, 200), isTrue, reason: 'free again');
    });

    test('after a drag they undo nothing of it, and are one step with it', () {
      final driver = on(blur: _radial)
        ..down(200, 200)
        ..move(240, 200)
        ..down(340, 200, pointer: 2)
        ..move(390, 200, pointer: 2)
        ..up()
        ..up(pointer: 2);

      expect(driver.blur.centerX, closeTo(0.6, 1e-4));
      expect(driver.blur.size, closeTo(0.525, 1e-4));
      expect(driver.steps, 1);
    });

    test('taken away, everything is where it was', () {
      final driver = on(blur: _radial)
        ..down(200, 200)
        ..move(240, 200)
        ..down(340, 200, pointer: 2)
        ..move(390, 200, pointer: 2);
      driver.canvas
        ..pointerCancel(1)
        ..pointerCancel(2);

      expect(driver.blur, _radial);
      expect(driver.events, isEmpty);
    });

    test('are the canvas’s without a blur, and in the other sections', () {
      for (final driver in [
        on(),
        on(blur: _radial, section: AdjustSection.tools),
        on(blur: _radial, section: AdjustSection.curves),
      ]) {
        expect(driver.down(200, 200), isTrue);
        expect(driver.down(300, 200, pointer: 2), isFalse);
        driver.canvas.pointerCancel(1);
        expect(driver.state.isReady, isTrue);
      }
    });

    test('of a trackpad size and turn it', () {
      final driver = on(blur: _linear);

      expect(driver.canvas.startTransform(const Offset(200, 200)), isTrue);
      driver.canvas
        ..updateTransform(scale: 1.2, rotation: 0.1)
        ..updateTransform(scale: 2, rotation: 0.5)
        ..endTransform();

      expect(driver.blur.size, closeTo(0.7, 1e-4));
      expect(driver.blur.angle.radians, closeTo(0.5, 1e-3));
      expect(driver.steps, 1);
      expect(
        on().canvas.startTransform(const Offset(200, 200)),
        isFalse,
        reason: 'no blur: the canvas zooms',
      );
    });
  });

  group('the curves under a finger', () {
    test('each fifth of the picture is a tone', () {
      for (final (index, level) in ToneLevel.values.indexed) {
        final driver = on(section: AdjustSection.curves)
          ..down(80.0 * index + 5, 200);
        expect(
          driver.state.phase,
          AdjustPhase$Curving(CurveChannel.all, level),
        );
        // It stays that tone, wherever the finger goes.
        driver
          ..move(399, 230)
          ..up();
        final curve = driver.state.part?.curves.all ?? ToneCurve.linear;
        expect(
          curve.of(level),
          closeTo((ToneCurve.linear.of(level) - 0.1).clamp(0, 1), 1e-4),
        );
      }
    });

    test('at an end it turns back at once', () {
      final driver = on(section: AdjustSection.curves)
        ..down(390, 200)
        ..move(390, 100)
        ..move(390, 130);

      expect(
        driver.state.part?.curves.all.of(ToneLevel.whites),
        closeTo(0.9, 1e-4),
      );
    });

    test('small moves add up, whatever their number', () {
      final driver = on(section: AdjustSection.curves)..down(200, 200);
      for (var step = 1; step <= 300; step++) {
        driver.move(200, 200 - step / 10);
      }
      driver.up();

      expect(
        driver.state.part?.curves.all.of(ToneLevel.midtones),
        closeTo(0.6, 1e-4),
      );
      expect(driver.steps, 1);
    });

    test('beside the picture they compare', () {
      final driver = on(section: AdjustSection.curves)..down(200, 20);

      expect(driver.state.phase, const AdjustPhase$Comparing());
    });
  });

  group('the scene', () {
    test('the blur on the canvas, while its section is open', () {
      final driver = on(blur: _radial.copyWith(centerX: 0.25));

      final scene = driver.blurScene;
      expect(scene.center, const Offset(100, 200));
      expect(scene.inner, closeTo(45, 1e-2));
      expect(scene.outer, closeTo(105, 1e-2));
      expect(scene.held, isNull);
      driver.down(100, 200);
      expect(driver.blurScene.held, AdjustBlurHandle.center);
      driver.up();

      driver.adjust.pickBlur(null);
      expect(driver.canvas.scene.value, isNull);
      driver.adjust
        ..pickBlur(RegionalBlurShape.linear)
        ..open(AdjustSection.tools);
      expect(driver.canvas.scene.value, isNull);
    });

    test('the curves: where they lie, whose, and the held tone', () {
      final driver = on(section: AdjustSection.curves);
      driver.adjust.pickChannel(CurveChannel.blue);
      driver.down(10, 200);

      expect(
        driver.canvas.scene.value,
        const AdjustScene$Curves(
          area: Rect.fromLTWH(0, 50, 400, 300),
          curves: ToneCurves.linear,
          channel: CurveChannel.blue,
          held: ToneLevel.blacks,
        ),
      );
    });

    test('nothing without a view, which also ends a drag', () {
      final driver = on(blur: _radial)
        ..down(200, 200)
        ..move(240, 200);
      driver.canvas.viewChanged(null);

      expect(driver.canvas.scene.value, isNull);
      expect(driver.state.isReady, isTrue);
      expect(driver.steps, 1);
      expect(driver.down(200, 200), isFalse);
    });

    test('while the picture is compared nothing lies over it', () {
      final driver = on(blur: _radial)..down(5, 55);

      expect(driver.canvas.scene.value, isNull);
    });
  });

  test('a burst of taps on the picture is no step', () {
    for (final section in AdjustSection.values) {
      final driver = on(blur: _linear, section: section);
      for (var tap = 0; tap < 10; tap++) {
        driver
          ..down(100, 100)
          ..up()
          ..down(300, 250)
          ..up();
      }
      expect(driver.events, isEmpty);
      expect(driver.state.part?.blur, _linear);
    }
  });

  test('the cursor over what can be held', () {
    final driver = on(blur: _radial);
    MouseCursor at(double x, double y) =>
        driver.canvas.hover(CanvasPointer(9, Offset(x, y)));

    expect(at(200, 200), SystemMouseCursors.grab);
    expect(at(5, 55), MouseCursor.defer);
  });
}
