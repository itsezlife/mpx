import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

const _exposure = AdjustSlider.tool(AdjustTool.exposure);
const _fade = AdjustSlider.tool(AdjustTool.fade);

void main() {
  group('a track', () {
    const track = AdjustTrack(start: 100, end: 300, thumb: 20);

    test('from its start to its end, and no further', () {
      for (final (position, both, up) in [
        (0.0, -1.0, 0.0),
        (100.0, -1.0, 0.0),
        (150.0, -0.5, 0.25),
        (200.0, 0.0, 0.5),
        (300.0, 1.0, 1.0),
        (900.0, 1.0, 1.0),
      ]) {
        expect(track.valueAt(position, _exposure), both);
        expect(track.valueAt(position, _fade), up);
      }
    });

    test('from right to left', () {
      const track = AdjustTrack(start: 300, end: 100);

      expect(track.valueAt(300, _fade), 0);
      expect(track.valueAt(150, _fade), 0.75);
      expect(track.positionOf(0.75, _fade), 150);
    });

    test('0 rests in the middle, and only where 0 is the middle', () {
      for (final position in [191.0, 200.0, 209.0]) {
        expect(track.valueAt(position, _exposure, restsAtZero: true), 0);
        expect(
          track.valueAt(position, _fade, restsAtZero: true),
          track.valueAt(position, _fade),
        );
      }
      // The rest of the way still covers all values.
      expect(
        track.valueAt(255, _exposure, restsAtZero: true),
        closeTo(0.5, 1e-9),
      );
      expect(track.valueAt(100, _exposure, restsAtZero: true), -1);
    });

    test('the thumb stands where its value was picked', () {
      for (final rests in [false, true]) {
        for (final slider in [_exposure, _fade]) {
          for (final value in [slider.min, 0.0, 0.3, 1.0]) {
            expect(
              track.valueAt(
                track.positionOf(value, slider, restsAtZero: rests),
                slider,
                restsAtZero: rests,
              ),
              closeTo(value, 1e-9),
            );
          }
        }
      }
    });

    test('one without length does not divide by it', () {
      const track = AdjustTrack(start: 100, end: 100, thumb: 20);

      expect(track.valueAt(150, _exposure, restsAtZero: true), -1);
      expect(track.positionOf(0.5, _exposure, restsAtZero: true), 100);
    });
  });

  test('a scale snaps to its steps and shows whole numbers', () {
    const fives = AdjustScale(signed: 50, step: 5);

    expect(fives.snap(0.33, _exposure), closeTo(0.3, 1e-9));
    expect(fives.snap(0.33, _fade), closeTo(0.35, 1e-9));
    expect(fives.numberOf(-0.3, _exposure), -15);
    expect(const AdjustScale().snap(0.3333, _fade), 0.3333);
  });
}
