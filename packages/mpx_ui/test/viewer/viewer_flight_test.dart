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
  // The part of the flight that shows: its rectangle within the clip.
  Rect? visible,
});

final _morph = find.byKey(const ValueKey('mpx-viewer-morph'));

/// What a clip under [of] lets through, in global coordinates.
Rect _clipOf(WidgetTester tester, Finder of) {
  final clip = find.descendant(of: of, matching: find.byType(ClipRect)).first;
  final box = tester.getRect(clip);
  final clipper = tester.widget<ClipRect>(clip).clipper;
  if (clipper == null) return box;
  return clipper.getClip(box.size).shift(box.topLeft);
}

/// The part of [rect] [clip] lets through; empty, at the clip's edge, when
/// none shows.
Rect _within(Rect rect, Rect clip) {
  final left = math.max(rect.left, clip.left);
  final top = math.max(rect.top, clip.top);
  final right = math.max(left, math.min(rect.right, clip.right));
  final bottom = math.max(top, math.min(rect.bottom, clip.bottom));
  return Rect.fromLTRB(left, top, right, bottom);
}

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
    visible: flying
        ? _within(tester.getRect(_morph), _clipOf(tester, _morph))
        : null,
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
  _ZoomedBridge(this._harness, {this.band});

  final ViewerHarness _harness;

  /// The surface's visible band unzoomed (under its header, above its
  /// composer), zoomed with it; none when null.
  final Rect? band;

  double get scale => _harness.backdrop.isEmpty ? 1 : _harness.backdrop.last;

  Rect _zoomed(Rect rect) {
    final center = viewerSize.center(Offset.zero);
    return Rect.fromPoints(
      center + (rect.topLeft - center) * scale,
      center + (rect.bottomRight - center) * scale,
    );
  }

  Rect get cell => _zoomed(originRect);

  Rect? get clip => switch (band) {
    final band? => _zoomed(band),
    null => null,
  };

  @override
  GalleryOrigin? originOf(int index) => index == 0
      ? GalleryOrigin(rect: cell, radius: _corners * scale, clip: clip)
      : null;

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

    // The cell's bottom (690) is under the composer: the band ends at 640.
    const band = Rect.fromLTRB(0, 80, 400, 640);

    testWidgets('clipped to the surface\'s visible band: what shows of the '
        'flight runs from the part of the cell inside the band to the '
        'fitted picture, each edge on the curve', (tester) async {
      final harness = ViewerHarness();
      harness.bridge.origins[0] = const GalleryOrigin(
        rect: originRect,
        radius: _corners,
        clip: band,
      );
      await harness.pump(tester, open: false, firstFrameOnly: true);

      final samples = await _record(tester, harness);
      final flight = samples.where((s) => s.rect != null).toList();
      expect(flight.last.ms, 192);
      final shown = _within(originRect, band);
      expect(shown.bottom, 640);
      for (final s in flight) {
        final p = _accelerateDecelerate(s.ms / 200);
        final at = 'open at ${s.ms} ms';
        // The flight itself is unchanged; only what shows of it is cut.
        _expectRect(s.rect!, Rect.lerp(originRect, fittedRect, p)!, at);
        _expectRect(s.visible!, Rect.lerp(shown, fittedRect, p)!, '$at shown');
      }
    });

    testWidgets('a cell under the header starts hidden by the band and comes '
        'out of its edge', (tester) async {
      const above = Rect.fromLTWH(20, 10, 120, 60);
      final harness = ViewerHarness();
      harness.bridge.origins[0] = const GalleryOrigin(rect: above, clip: band);
      await harness.pump(tester, open: false, firstFrameOnly: true);

      final samples = await _record(tester, harness);
      final flight = samples.where((s) => s.rect != null).toList();
      expect(flight.first.visible!.height, 0);
      for (final s in flight) {
        final p = _accelerateDecelerate(s.ms / 200);
        // The band's top edge runs to the fitted top; the cell's bottom to
        // the fitted bottom.
        final top = ui.lerpDouble(band.top, fittedRect.top, p)!;
        final bottom = ui.lerpDouble(above.bottom, fittedRect.bottom, p)!;
        expect(
          s.visible!.height,
          closeTo(math.max(0, bottom - top), 0.01),
          reason: 'open at ${s.ms} ms',
        );
      }
    });

    testWidgets('the close lands on the part of the cell inside the band, '
        'both read where they are drawn on every frame', (tester) async {
      final harness = ViewerHarness();
      final bridge = _ZoomedBridge(harness, band: band);
      await harness.pump(tester, bridge: bridge);

      unawaited(harness.state(tester).close());
      final samples = await _record(tester, harness, zoomed: bridge);
      final flight = samples.where((s) => s.rect != null).toList();
      expect(flight.last.ms, 192);
      for (final s in flight) {
        final p = _accelerateDecelerate(s.ms / 200);
        final at = 'close at ${s.ms} ms';
        final clip = _within(s.cell!, _zoomedAt(band, s.scale));
        _expectRect(s.visible!, Rect.lerp(fittedRect, clip, p)!, at);
      }
      expect(samples.last.cellHidden, isFalse);
    });
  });

  group('the iOS flight', () {
    const ios = ViewerPolicy.$IOS;
    // The cell's bottom (690) is under the composer: the band ends at 640.
    const band = Rect.fromLTRB(0, 80, 400, 640);

    testWidgets('opens as a cross-fade, frame by frame: the cell\'s copy '
        'under the background and the surface\'s bars fades out over 250 ms, '
        'the square picture over it fades in over 100 ms, both in the window '
        'whose centre moves in 210 ms and size in 250 ms', (tester) async {
      final harness = ViewerHarness();
      harness.bridge.origins[0] = const GalleryOrigin(
        rect: originRect,
        radius: _corners,
        clip: band,
      );
      await harness.pump(
        tester,
        policy: ios,
        open: false,
        firstFrameOnly: true,
      );

      final samples = await _recordFade(tester, harness);
      final flight = samples.where((s) => s.window != null).toList();
      expect(flight.first.ms, 0);
      expect(flight.last.ms, 240);
      for (final s in flight) {
        final at = 'open at ${s.ms} ms';
        final window = _iosWindow(originRect, fittedRect, s.ms);
        _expectRect(s.window!, window, at);
        expect(s.picture, closeTo(_on(_iosFade, s.ms, 100), 1e-6), reason: at);
        _expectCorners(s.pictureCorners!, BorderRadius.zero, '$at picture');
        // The copy keeps the cell's look, stretched with the window, and
        // shows only where the surface shows the cell: under its bars.
        _expectRect(s.surfaceCopy!, window, '$at copy');
        expect(
          s.surfaceOpacity,
          closeTo(1 - _on(_iosFade, s.ms, 250), 1e-6),
          reason: '$at copy',
        );
        _expectRect(s.surfaceClip!, band, '$at copy clip');
        expect(s.viewerCopy, isNull, reason: '$at: no copy over a photo');
        expect(
          s.background,
          closeTo(math.min(1, s.ms / 150), 1e-6),
          reason: '$at background',
        );
        expect(s.cellHidden, isTrue, reason: at);
      }
      expect(samples.last.window, isNull);
      expect(_surfaceCopy, findsNothing);
      expect(harness.state(tester).isOpen, isTrue);
    });

    testWidgets('the copy is the cell\'s picture at the cell\'s size with its '
        'corners, stretched to the window, under the background; the picture '
        'is over it', (tester) async {
      final harness = ViewerHarness();
      harness.bridge.origins[0] = const GalleryOrigin(
        rect: originRect,
        radius: _corners,
        clip: band,
      );
      await harness.pump(
        tester,
        policy: ios,
        open: false,
        firstFrameOnly: true,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 64));
      _expectCellCopy(tester, _surfaceCopy, originRect, 'open');
      _expectLayers(tester, below: _surfaceCopy, above: _morph);
    });

    testWidgets('closes onto the cell where it is drawn: the picture and the '
        'copy over the background fade out in 80 ms, the copy under it fades '
        'in over 25 ms, the background goes in 100 ms; the cell shows on the '
        'landing frame', (tester) async {
      final harness = ViewerHarness();
      final bridge = _ZoomedBridge(harness, band: band);
      await harness.pump(tester, policy: ios, bridge: bridge);
      // The chat behind settles at 0.94 after 450 ms.
      await tester.pump(const Duration(milliseconds: 300));

      unawaited(harness.state(tester).close());
      final samples = await _recordFade(tester, harness, zoomed: bridge);
      final flight = samples.where((s) => s.window != null).toList();
      expect(flight.last.ms, 240);
      for (final s in flight) {
        final at = 'close at ${s.ms} ms';
        final window = _iosWindow(fittedRect, s.cell!, s.ms, centre: 250);
        _expectRect(s.window!, window, at);
        expect(
          s.picture,
          closeTo(1 - _on(_iosFade, s.ms, 80), 1e-6),
          reason: at,
        );
        _expectRect(s.viewerCopy!, window, '$at viewer copy');
        expect(
          s.viewerOpacity,
          closeTo(1 - _on(_iosFade, s.ms, 80), 1e-6),
          reason: '$at viewer copy',
        );
        _expectRect(s.surfaceCopy!, window, '$at surface copy');
        expect(
          s.surfaceOpacity,
          closeTo(_on(_iosFade, s.ms, 25), 1e-6),
          reason: '$at surface copy',
        );
        _expectRect(s.surfaceClip!, s.cellClip!, '$at copy clip');
        expect(
          s.background,
          closeTo(1 - math.min(1, s.ms / 100), 1e-6),
          reason: '$at background',
        );
        expect(s.cellHidden, isTrue, reason: at);
      }
      final landing = samples.last;
      expect(landing.window, isNull);
      expect(landing.surfaceCopy, isNull);
      expect(landing.cellHidden, isFalse);
      expect(harness.closed, 1);
    });

    testWidgets('a video: the window moves and grows in 250 ms, a copy over '
        'the background fades in over 200 ms; the close fades the picture '
        'in 200 ms, that copy in 180 ms, and brings the other in over 100 ms', (
      tester,
    ) async {
      final harness = ViewerHarness(
        items: ViewerHarness.videos(1),
        videoDuration: const Duration(seconds: 60),
      );
      harness.bridge.origins[0] = const GalleryOrigin(
        rect: originRect,
        radius: _corners,
        clip: band,
      );
      await harness.pump(
        tester,
        policy: ios,
        open: false,
        firstFrameOnly: true,
      );

      final open = await _recordFade(tester, harness);
      for (final s in open.where((s) => s.window != null)) {
        final at = 'open at ${s.ms} ms';
        final window = _iosWindow(originRect, fittedRect, s.ms, centre: 250);
        _expectRect(s.window!, window, at);
        expect(s.picture, closeTo(_on(_iosFade, s.ms, 100), 1e-6), reason: at);
        _expectRect(s.viewerCopy!, window, '$at viewer copy');
        expect(
          s.viewerOpacity,
          closeTo(_on(_iosFade, s.ms, 200), 1e-6),
          reason: '$at viewer copy',
        );
        expect(
          s.surfaceOpacity,
          closeTo(1 - _on(_iosFade, s.ms, 250), 1e-6),
          reason: '$at surface copy',
        );
      }

      await tester.pump(const Duration(milliseconds: 300));
      unawaited(harness.state(tester).close());
      final close = await _recordFade(tester, harness);
      final flight = close.where((s) => s.window != null).toList();
      expect(flight.last.ms, 240);
      for (final s in flight) {
        final at = 'close at ${s.ms} ms';
        expect(
          s.picture,
          closeTo(1 - _on(_iosFade, s.ms, 200), 1e-6),
          reason: at,
        );
        expect(
          s.viewerOpacity,
          closeTo(1 - _on(_iosFade, s.ms, 180), 1e-6),
          reason: '$at viewer copy',
        );
        expect(
          s.surfaceOpacity,
          closeTo(_on(_iosFade, s.ms, 100), 1e-6),
          reason: '$at surface copy',
        );
      }
      expect(close.last.cellHidden, isFalse);
    });

    testWidgets('the chat behind shrinks to 0.94 on its own spring over '
        '450 ms, past the flight, and grows back to 1 the same way from the '
        'close', (tester) async {
      final harness = ViewerHarness();
      await harness.pump(
        tester,
        policy: ios,
        open: false,
        firstFrameOnly: true,
      );
      await tester.pump();
      final opening = <(int, double)>[];
      for (var ms = 0; ms <= 480; ms += 16) {
        if (ms > 0) await tester.pump(_frame);
        opening.add((ms, harness.backdrop.last));
      }
      for (final (ms, scale) in opening) {
        final expected = 1 - 0.06 * _chatSpring(math.min(1, ms / 450));
        expect(scale, closeTo(expected, 1e-6), reason: 'open at $ms ms');
      }
      expect(harness.state(tester).isOpen, isTrue);

      unawaited(harness.state(tester).close());
      await tester.pump();
      final closing = <(int, double)>[];
      for (var ms = 0; ms <= 480; ms += 16) {
        if (ms > 0) await tester.pump(_frame);
        closing.add((ms, harness.backdrop.last));
      }
      for (final (ms, scale) in closing) {
        final expected = 0.94 + 0.06 * _chatSpring(math.min(1, ms / 450));
        expect(scale, closeTo(expected, 1e-6), reason: 'close at $ms ms');
      }
      expect(harness.closed, 1);
    });

    testWidgets('a dismiss drag rolls the chat back by how far the picture is '
        'pulled, all the way at 150 pt, and a release short of the close '
        'springs it back', (tester) async {
      final harness = ViewerHarness();
      await harness.pump(tester, policy: ios);
      await tester.pump(const Duration(milliseconds: 300));
      final gesture = await tester.startGesture(const Offset(200, 400));
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      final drag = harness.state(tester).dragOffset;
      expect(drag, inExclusiveRange(0, 150));
      expect(harness.backdrop.last, closeTo(1 - 0.06 * (1 - drag / 150), 1e-6));
      await gesture.moveBy(const Offset(0, 120));
      await tester.pump();
      expect(harness.state(tester).dragOffset, greaterThan(150));
      expect(harness.backdrop.last, closeTo(1, 1e-6));
      // Back short of the close: a quarter of the height is 200.
      await gesture.moveBy(const Offset(0, -100));
      await tester.pump();
      final released = harness.backdrop.last;
      // Held still before the release: no fling.
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 225));
      final from = 1 - released;
      expect(
        harness.backdrop.last,
        closeTo(1 - from - (0.06 - from) * _chatSpring(225 / 450), 1e-6),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(harness.backdrop.last, closeTo(0.94, 1e-6));
    });
  });
}

// --- iOS ----------------------------------------------------------------------

/// The iOS layers' spring at 0.21 and 0.25 s: not a spring, a cubic.
const Cubic _iosMove = Cubic(0.38, 0.7, 0.125, 1);

/// The platform's default fade: ease in, ease out.
const Cubic _iosFade = Cubic(0.42, 0, 0.58, 1);

double _on(Curve curve, int ms, int over) =>
    curve.transform(math.min(1, ms / over));

/// The window on the frame [ms] ms in: its centre on the move's [centre]
/// ms, its size on [size] ms.
Rect _iosWindow(
  Rect from,
  Rect to,
  int ms, {
  int centre = 210,
  int size = 250,
}) {
  final c = _on(_iosMove, ms, centre);
  final s = _on(_iosMove, ms, size);
  return Rect.fromCenter(
    center: Offset.lerp(from.center, to.center, c)!,
    width: ui.lerpDouble(from.width, to.width, s)!,
    height: ui.lerpDouble(from.height, to.height, s)!,
  );
}

final _surfaceCopy = find.byKey(const ValueKey('mpx-viewer-surface-copy'));
final _viewerCopy = find.byKey(const ValueKey('mpx-viewer-copy'));
final _background = find.byKey(const ValueKey('mpx-viewer-background'));

double _opacityIn(WidgetTester tester, Finder of) => tester
    .widget<Opacity>(
      find.descendant(of: of, matching: find.byType(Opacity)).first,
    )
    .opacity;

/// One frame of the cross-fade: the picture, each copy of the cell (null
/// when it is not drawn) and the background.
typedef _Fade = ({
  int ms,
  Rect? window,
  double picture,
  BorderRadius? pictureCorners,
  Rect? surfaceCopy,
  double? surfaceOpacity,
  Rect? surfaceClip,
  Rect? viewerCopy,
  double? viewerOpacity,
  double background,
  bool cellHidden,
  Rect? cell,
  Rect? cellClip,
});

_Fade _fade(
  WidgetTester tester,
  ViewerHarness harness,
  int ms,
  _ZoomedBridge? zoomed,
) {
  final flying = _morph.evaluate().isNotEmpty;
  final surface = _surfaceCopy.evaluate().isNotEmpty;
  final viewer = _viewerCopy.evaluate().isNotEmpty;
  return (
    ms: ms,
    window: flying ? tester.getRect(_morph) : null,
    picture: flying ? _opacityIn(tester, _morph) : 0,
    pictureCorners: flying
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
    surfaceCopy: surface ? tester.getRect(_surfaceCopy) : null,
    surfaceOpacity: surface ? _opacityIn(tester, _surfaceCopy) : null,
    surfaceClip: surface ? _clipOf(tester, _surfaceCopy) : null,
    viewerCopy: viewer ? tester.getRect(_viewerCopy) : null,
    viewerOpacity: viewer ? _opacityIn(tester, _viewerCopy) : null,
    background: harness.state(tester).backgroundOpacity,
    cellHidden: harness.bridge.hidden.contains(0),
    cell: zoomed?.cell,
    cellClip: zoomed?.clip,
  );
}

Future<List<_Fade>> _recordFade(
  WidgetTester tester,
  ViewerHarness harness, {
  _ZoomedBridge? zoomed,
}) async {
  final samples = <_Fade>[];
  await tester.pump();
  samples.add(_fade(tester, harness, 0, zoomed));
  for (var ms = _frame.inMilliseconds; ms <= 400; ms += _frame.inMilliseconds) {
    await tester.pump(_frame);
    samples.add(_fade(tester, harness, ms, zoomed));
    if (samples.last.window == null) break;
  }
  return samples;
}

/// The copy of the cell: the cell's picture at the cell's size with the
/// cell's corners, stretched to the window.
void _expectCellCopy(WidgetTester tester, Finder copy, Rect cell, String at) {
  final rounded = find
      .descendant(of: copy, matching: find.byType(ClipRRect))
      .first;
  expect(tester.widget<ClipRRect>(rounded).borderRadius, _corners);
  // Laid out at the cell's size, then scaled to the window.
  expect(tester.getSize(rounded).width, closeTo(cell.width, 0.01));
  expect(tester.getSize(rounded).height, closeTo(cell.height, 0.01));
  expect(
    tester
        .widget<FittedBox>(
          find.descendant(of: copy, matching: find.byType(FittedBox)).first,
        )
        .fit,
    BoxFit.fill,
    reason: '$at: stretched, not fitted',
  );
}

/// Whether the viewer paints [below] under its background and [above]
/// over it.
void _expectLayers(WidgetTester tester, {Finder? below, Finder? above}) {
  final stack = tester.widget<Stack>(
    find.ancestor(of: _background, matching: find.byType(Stack)).first,
  );
  final keys = [for (final child in stack.children) child.key];
  final background = keys.indexOf(const ValueKey('mpx-viewer-background'));
  if (below != null) {
    final key = below.evaluate().single.widget.key;
    expect(keys.indexOf(key), inInclusiveRange(0, background - 1));
  }
  if (above != null) {
    expect(
      find.ancestor(of: above, matching: find.byWidget(stack)),
      findsOneWidget,
    );
    final key = above.evaluate().single.widget.key;
    expect(keys.indexOf(key), anyOf(-1, greaterThan(background)));
  }
}

/// The chat's own spring (mass 5, stiffness 900, damping 180, from rest),
/// run over the time it takes to settle within a thousandth, at [u] of
/// that time: its roots are -6 and -30.
double _chatSpring(double u) {
  double displaced(double t) =>
      1.25 * math.exp(-6 * t) - 0.25 * math.exp(-30 * t);
  final settle = math.log(1250) / 6;
  return (1 - displaced(u * settle)) / (1 - displaced(settle));
}

/// [rect] zoomed by [scale] about the screen's centre.
Rect _zoomedAt(Rect rect, double scale) {
  final center = viewerSize.center(Offset.zero);
  return Rect.fromPoints(
    center + (rect.topLeft - center) * scale,
    center + (rect.bottomRight - center) * scale,
  );
}
