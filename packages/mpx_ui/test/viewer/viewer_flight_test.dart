import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_ui/mpx_ui.dart';

import 'viewer_harness.dart';

// The flight between a cell and the viewer, frame by frame under the fake
// clock: its rectangle, each corner's radius, whether the cell is hidden and
// the background's opacity, against the values the Android preset names.

const Duration _frame = Duration(milliseconds: 16);

/// A cell with a different radius at each corner: a tile at the bubble's
/// corner of an album.
const BorderRadius _corners = BorderRadius.only(
  topLeft: Radius.circular(12),
  topRight: Radius.circular(4),
  bottomRight: Radius.circular(18),
);

/// The platform's default accelerate-then-decelerate interpolator.
double _accelerateDecelerate(double t) => math.cos((t + 1) * math.pi) / 2 + 0.5;

/// One frame of the flight.
typedef _Sample = ({
  int ms,
  Rect? rect,
  BorderRadius? radius,
  bool cellHidden,
  double background,
  // The cell's place and the surface's zoom on that frame, with a zoomed
  // bridge.
  Rect? cell,
  double scale,
});

final _morph = find.byKey(const ValueKey('mpx-viewer-morph'));

_Sample _sample(
  WidgetTester tester,
  ViewerHarness harness,
  int ms,
  _ZoomedBridge? zoomed,
) {
  final flying = _morph.evaluate().isNotEmpty;
  return (
    cell: zoomed?.cell,
    scale: zoomed?.scale ?? 1,
    ms: ms,
    rect: flying ? tester.getRect(_morph) : null,
    radius: flying
        ? tester
                  .widget<ClipRRect>(
                    find
                        .descendant(
                          of: _morph,
                          matching: find.byType(ClipRRect),
                        )
                        .first,
                  )
                  .borderRadius
              as BorderRadius
        : null,
    cellHidden: harness.bridge.hidden.contains(0),
    background: harness.state(tester).backgroundOpacity,
  );
}

/// Pumps the flight that starts on the next frame, recording every frame
/// until the flight is gone (and one frame after).
Future<List<_Sample>> _record(
  WidgetTester tester,
  ViewerHarness harness, {
  _ZoomedBridge? zoomed,
}) async {
  final samples = <_Sample>[];
  await tester.pump();
  samples.add(_sample(tester, harness, 0, zoomed));
  for (var ms = _frame.inMilliseconds; ms <= 400; ms += _frame.inMilliseconds) {
    await tester.pump(_frame);
    samples.add(_sample(tester, harness, ms, zoomed));
    if (samples.last.rect == null) break;
  }
  return samples;
}

/// The picture's width covering [box] at the items' 4:3.
double _coverWidth(Rect box) => math.max(box.width, box.height * 4 / 3);

/// Each corner as the reference draws it: interpolated from [from] to [to]
/// and drawn at the picture's scale, which runs from [fromWidth] to
/// [toWidth] with the cell's picture [cellWidth] as 1.
BorderRadius _expectedCorners(
  BorderRadius from,
  BorderRadius to,
  double p, {
  required double fromWidth,
  required double toWidth,
  required double cellWidth,
}) {
  final scale = ui.lerpDouble(fromWidth, toWidth, p)! / cellWidth;
  Radius corner(Radius a, Radius b) =>
      Radius.circular(ui.lerpDouble(a.x, b.x, p)! * scale);
  return BorderRadius.only(
    topLeft: corner(from.topLeft, to.topLeft),
    topRight: corner(from.topRight, to.topRight),
    bottomLeft: corner(from.bottomLeft, to.bottomLeft),
    bottomRight: corner(from.bottomRight, to.bottomRight),
  );
}

void _expectRect(Rect actual, Rect expected, String at) {
  expect(actual.left, closeTo(expected.left, 0.01), reason: '$at left');
  expect(actual.top, closeTo(expected.top, 0.01), reason: '$at top');
  expect(actual.width, closeTo(expected.width, 0.01), reason: '$at width');
  expect(actual.height, closeTo(expected.height, 0.01), reason: '$at height');
}

void _expectCorners(BorderRadius actual, BorderRadius expected, String at) {
  for (final (name, a, e) in [
    ('topLeft', actual.topLeft, expected.topLeft),
    ('topRight', actual.topRight, expected.topRight),
    ('bottomLeft', actual.bottomLeft, expected.bottomLeft),
    ('bottomRight', actual.bottomRight, expected.bottomRight),
  ]) {
    expect(a.x, closeTo(e.x, 0.01), reason: '$at $name');
    expect(a.y, closeTo(e.y, 0.01), reason: '$at $name');
  }
}

/// The harness's bridge, the cell drawn in a surface the viewer zooms
/// about the screen's centre ([ViewerPolicy.backdropScale]): its place
/// follows the scale the viewer reported last.
final class _ZoomedBridge implements OriginBridge {
  _ZoomedBridge(this._harness);

  final ViewerHarness _harness;

  double get scale => _harness.backdrop.isEmpty ? 1 : _harness.backdrop.last;

  Rect get cell {
    final center = viewerSize.center(Offset.zero);
    return Rect.fromPoints(
      center + (originRect.topLeft - center) * scale,
      center + (originRect.bottomRight - center) * scale,
    );
  }

  @override
  GalleryOrigin? originOf(int index) =>
      index == 0 ? GalleryOrigin(rect: cell, radius: _corners * scale) : null;

  @override
  ui.Image? frameOf(int index) => _harness.bridge.frameOf(index);

  @override
  Future<void> reveal(int index) => _harness.bridge.reveal(index);

  @override
  void setCovered(int index, {required bool covered}) =>
      _harness.bridge.setCovered(index, covered: covered);

  @override
  void setHidden(int index, {required bool hidden}) =>
      _harness.bridge.setHidden(index, hidden: hidden);

  @override
  void handBack(int index, Duration position) =>
      _harness.bridge.handBack(index, position);
}

void main() {
  group('the Android flight', () {
    testWidgets('opens on the platform\'s accelerate-decelerate curve in '
        '200 ms: the rectangle, the background and each corner, drawn at '
        'the picture\'s scale, frame by frame', (tester) async {
      final harness = ViewerHarness();
      harness.bridge.origins[0] = const GalleryOrigin(
        rect: originRect,
        radius: _corners,
      );
      await harness.pump(tester, open: false, firstFrameOnly: true);

      final samples = await _record(tester, harness);
      final flight = samples.where((s) => s.rect != null).toList();
      expect(flight.first.ms, 0);
      // 200 ms: the last frame with the flight is the one before 200.
      expect(flight.last.ms, 192);
      for (final s in flight) {
        final p = _accelerateDecelerate(s.ms / 200);
        final at = 'open at ${s.ms} ms';
        _expectRect(s.rect!, Rect.lerp(originRect, fittedRect, p)!, at);
        _expectCorners(
          s.radius!,
          _expectedCorners(
            _corners,
            BorderRadius.zero,
            p,
            fromWidth: _coverWidth(originRect),
            toWidth: fittedRect.width,
            cellWidth: _coverWidth(originRect),
          ),
          at,
        );
        expect(s.background, closeTo(p, 1e-6), reason: '$at background');
        expect(s.cellHidden, isTrue, reason: '$at the cell is hidden');
      }
      // Landed: the page shows, the cell stays hidden under the viewer.
      expect(samples.last.rect, isNull);
      expect(samples.last.cellHidden, isTrue);
      expect(harness.state(tester).isOpen, isTrue);
    });

    testWidgets('a cell with one rounded corner (a tile at the bubble\'s '
        'corner) keeps the other three square through the flight', (
      tester,
    ) async {
      const oneCorner = BorderRadius.only(bottomLeft: Radius.circular(16));
      final harness = ViewerHarness();
      harness.bridge.origins[0] = const GalleryOrigin(
        rect: originRect,
        radius: oneCorner,
      );
      await harness.pump(tester, open: false, firstFrameOnly: true);

      final samples = await _record(tester, harness);
      for (final s in samples.where((s) => s.rect != null)) {
        expect(s.radius!.topLeft, Radius.zero);
        expect(s.radius!.topRight, Radius.zero);
        expect(s.radius!.bottomRight, Radius.zero);
        if (s.ms < 192) expect(s.radius!.bottomLeft.x, greaterThan(0));
      }
    });

    testWidgets('closes onto the cell where it is drawn on every frame, the '
        'surface behind settling from its zoom: the last frame of the flight '
        'is on the cell, the cell shows again on the landing frame', (
      tester,
    ) async {
      final harness = ViewerHarness();
      final bridge = _ZoomedBridge(harness);
      await harness.pump(tester, bridge: bridge);
      expect(bridge.scale, closeTo(1.1, 1e-9));

      unawaited(harness.state(tester).close());
      final samples = await _record(tester, harness, zoomed: bridge);
      final flight = samples.where((s) => s.rect != null).toList();
      expect(flight.last.ms, 192);
      for (final s in flight) {
        final p = _accelerateDecelerate(s.ms / 200);
        final at = 'close at ${s.ms} ms';
        final cell = s.cell!;
        _expectRect(s.rect!, Rect.lerp(fittedRect, cell, p)!, at);
        _expectCorners(
          s.radius!,
          _expectedCorners(
            BorderRadius.zero,
            _corners * s.scale,
            p,
            fromWidth: fittedRect.width,
            toWidth: _coverWidth(cell),
            cellWidth: _coverWidth(cell),
          ),
          at,
        );
        expect(s.background, closeTo(1 - p, 1e-6), reason: '$at background');
        expect(s.cellHidden, isTrue, reason: '$at the cell is hidden');
      }
      // The frame the flight ends on is the one the cell is back on, at
      // its place behind the viewer, now unzoomed.
      final landing = samples.last;
      expect(landing.rect, isNull);
      expect(landing.cellHidden, isFalse);
      expect(bridge.scale, 1);
      expect(harness.closed, 1);
    });

    testWidgets('a drag that dismisses closes the same way: from where the '
        'picture was dropped onto the cell where it is drawn', (tester) async {
      final harness = ViewerHarness();
      final bridge = _ZoomedBridge(harness);
      await harness.pump(tester, bridge: bridge);

      final gesture = await tester.startGesture(const Offset(200, 400));
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 140));
      await tester.pump();
      final drag = harness.state(tester).dragOffset;
      expect(drag, greaterThan(800 / 6));
      final background = harness.state(tester).backgroundOpacity;
      await gesture.up();

      final samples = await _record(tester, harness, zoomed: bridge);
      final flight = samples.where((s) => s.rect != null).toList();
      final from = fittedRect.shift(Offset(0, drag));
      for (final s in flight) {
        final p = _accelerateDecelerate(s.ms / 200);
        final at = 'dismiss at ${s.ms} ms';
        final cell = s.cell!;
        _expectRect(s.rect!, Rect.lerp(from, cell, p)!, at);
        _expectCorners(
          s.radius!,
          _expectedCorners(
            BorderRadius.zero,
            _corners * s.scale,
            p,
            fromWidth: from.width,
            toWidth: _coverWidth(cell),
            cellWidth: _coverWidth(cell),
          ),
          at,
        );
        expect(
          s.background,
          closeTo(background * (1 - p), 1e-6),
          reason: '$at background',
        );
        expect(s.cellHidden, isTrue, reason: '$at the cell is hidden');
      }
      expect(samples.last.rect, isNull);
      expect(samples.last.cellHidden, isFalse);
      expect(harness.closed, 1);
    });
  });
}
