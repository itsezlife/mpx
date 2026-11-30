import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_ui/mpx_ui.dart';

import '../library/library_picker_test.dart';
import 'viewer_harness.dart';

// The flight layer a host mounts between its content and its chrome: the
// viewer draws the flying picture there too, uncut, so the chrome covers it
// as it covers the item; without one the viewer flies alone.

const Duration _frame = Duration(milliseconds: 16);

/// A cell half under the surface's composer: the band (the part of the
/// surface its chrome leaves uncovered) ends at 700, the cell at 740.
const Rect _cell = Rect.fromLTWH(20, 650, 120, 90);
const Rect _band = Rect.fromLTWH(0, 100, 400, 600);
const BorderRadius _corners = BorderRadius.only(
  topLeft: Radius.circular(12),
  bottomRight: Radius.circular(18),
);

final _morph = find.byKey(const ValueKey('mpx-viewer-morph'));
final _copy = find.byKey(const ValueKey('mpx-viewer-flight-copy'));
final _surfaceCopy = find.byKey(const ValueKey('mpx-viewer-surface-copy'));

/// The host's surface under the viewer: its content and, over it, the
/// flight layer, the whole drawn at [zoom] about the screen's centre.
Widget Function(Widget) _surface(ViewerFlightLink? link, {double zoom = 1}) =>
    (viewer) => Stack(
      fit: StackFit.expand,
      children: [
        Transform.scale(
          scale: zoom,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const SizedBox.expand(),
              if (link != null) ViewerFlightLayer(link: link),
            ],
          ),
        ),
        viewer,
      ],
    );

/// What a clip under [of] lets through, in global coordinates; null when
/// nothing under it clips.
Rect? _clipOf(WidgetTester tester, Finder of) {
  final clips = find.descendant(of: of, matching: find.byType(ClipRect));
  if (clips.evaluate().isEmpty) return null;
  final clip = clips.first;
  final box = tester.getRect(clip);
  final clipper = tester.widget<ClipRect>(clip).clipper;
  if (clipper == null) return box;
  return clipper.getClip(box.size).shift(box.topLeft);
}

BorderRadius _cornersOf(WidgetTester tester, Finder of) =>
    tester
            .widget<ClipRRect>(
              find.descendant(of: of, matching: find.byType(ClipRRect)).first,
            )
            .borderRadius
        as BorderRadius;

void _expectRect(Rect actual, Rect expected, String at) {
  expect(actual.left, closeTo(expected.left, 0.01), reason: '$at left');
  expect(actual.top, closeTo(expected.top, 0.01), reason: '$at top');
  expect(actual.right, closeTo(expected.right, 0.01), reason: '$at right');
  expect(actual.bottom, closeTo(expected.bottom, 0.01), reason: '$at bottom');
}

ViewerHarness _harness() {
  final harness = ViewerHarness();
  harness.bridge.origins[0] = const GalleryOrigin(
    rect: _cell,
    radius: _corners,
    clip: _band,
  );
  return harness;
}

/// Pumps frames until the flight is gone, checking each one with [check];
/// returns the number of frames with a flight.
Future<int> _eachFrame(
  WidgetTester tester,
  void Function(String at) check,
) async {
  var frames = 0;
  await tester.pump();
  for (var ms = 0; ms <= 400; ms += _frame.inMilliseconds) {
    if (ms > 0) await tester.pump(_frame);
    if (_morph.evaluate().isEmpty) break;
    frames++;
    check('at $ms ms');
  }
  return frames;
}

/// Checks that the layer's copy stands where the viewer's picture stands,
/// with its corners, and is cut by nothing but the layer's box.
void _expectCopyMatches(WidgetTester tester, String at) {
  expect(_copy, findsOneWidget, reason: '$at the copy is in the layer');
  expect(
    find.descendant(of: find.byType(ViewerFlightLayer), matching: _copy),
    findsOneWidget,
    reason: '$at the copy is under the surface\'s chrome',
  );
  _expectRect(tester.getRect(_copy), tester.getRect(_morph), at);
  expect(
    _cornersOf(tester, _copy),
    _cornersOf(tester, _morph),
    reason: '$at corners',
  );
  expect(_clipOf(tester, _copy), isNull, reason: '$at the copy is not cut');
}

void main() {
  group('with a host layer', () {
    testWidgets('the open draws the picture in the layer too, on every '
        'frame where the viewer draws it, with its corners and uncut; the '
        "viewer's own stays cut to the band", (tester) async {
      final harness = _harness();
      final link = ViewerFlightLink();
      addTearDown(link.dispose);
      await harness.pump(
        tester,
        open: false,
        firstFrameOnly: true,
        flightLink: link,
        surface: _surface(link),
      );

      var first = true;
      final frames = await _eachFrame(tester, (at) {
        _expectCopyMatches(tester, at);
        if (first) {
          // The first frame stands on the cell: the layer's copy shows all
          // of it, the part under the composer included.
          _expectRect(tester.getRect(_copy), _cell, at);
          expect(_clipOf(tester, _morph)!.bottom, closeTo(700, 0.01));
          first = false;
        }
      });
      expect(frames, greaterThan(5));
      // Open: the pages show and the layer is empty.
      expect(harness.state(tester).isOpen, isTrue);
      expect(_copy, findsNothing);
    });

    testWidgets('the close draws it in the layer to the landing, and the '
        'layer is empty the frame the cell shows again', (tester) async {
      final harness = _harness();
      final link = ViewerFlightLink();
      addTearDown(link.dispose);
      await harness.pump(tester, flightLink: link, surface: _surface(link));

      unawaited(harness.state(tester).close());
      Rect? last;
      await _eachFrame(tester, (at) {
        _expectCopyMatches(tester, at);
        last = tester.getRect(_copy);
      });
      // The last frame stands next to the cell; the copy's bottom is the
      // cell's own, under the composer, past the band the viewer's stops at.
      expect(last!.bottom, greaterThan(_band.bottom));
      expect((last!.bottom - _cell.bottom).abs(), lessThan(2));
      expect(_copy, findsNothing);
      expect(harness.bridge.hidden, isNot(contains(0)));
      expect(harness.closed, 1);
    });

    testWidgets('a dismiss drag let go flies in the layer from where it was '
        'dragged', (tester) async {
      final harness = _harness();
      final link = ViewerFlightLink();
      addTearDown(link.dispose);
      await harness.pump(tester, flightLink: link, surface: _surface(link));

      final gesture = await tester.startGesture(const Offset(200, 400));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0, 30));
        await tester.pump(_frame);
      }
      await gesture.up();
      final frames = await _eachFrame(
        tester,
        (at) => _expectCopyMatches(tester, at),
      );
      expect(frames, greaterThan(5));
      expect(harness.closed, 1);
    });

    testWidgets('a layer in a zoomed surface draws the copy where the '
        "viewer's picture is on screen", (tester) async {
      final harness = _harness();
      final link = ViewerFlightLink();
      addTearDown(link.dispose);
      await harness.pump(
        tester,
        open: false,
        firstFrameOnly: true,
        flightLink: link,
        surface: _surface(link, zoom: 1.1),
      );
      final frames = await _eachFrame(
        tester,
        (at) => _expectCopyMatches(tester, at),
      );
      expect(frames, greaterThan(5));
    });

    testWidgets("the iOS cross-fade's copy of the cell flies in the layer, "
        'uncut, and not in the viewer', (tester) async {
      final harness = _harness();
      final link = ViewerFlightLink();
      addTearDown(link.dispose);
      await harness.pump(
        tester,
        policy: ViewerPolicy.$IOS,
        open: false,
        firstFrameOnly: true,
        flightLink: link,
        surface: _surface(link),
      );
      await tester.pump();
      await tester.pump(_frame);
      expect(_surfaceCopy, findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ViewerFlightLayer),
          matching: _surfaceCopy,
        ),
        findsOneWidget,
      );
      expect(_clipOf(tester, _surfaceCopy), isNull);
      await tester.pump(const Duration(seconds: 1));
      expect(_surfaceCopy, findsNothing);
    });
  });

  group('without a host layer', () {
    for (final (name, withLink) in [
      ('no link', false),
      ('a link no layer is mounted with', true),
    ]) {
      testWidgets('($name) the viewer flies alone, cut to the band, as '
          'before', (tester) async {
        final harness = _harness();
        final link = withLink ? ViewerFlightLink() : null;
        if (link != null) addTearDown(link.dispose);
        await harness.pump(
          tester,
          open: false,
          firstFrameOnly: true,
          flightLink: link,
          surface: _surface(null),
        );
        var first = true;
        final frames = await _eachFrame(tester, (at) {
          expect(_copy, findsNothing, reason: at);
          if (first) {
            _expectRect(tester.getRect(_morph), _cell, at);
            expect(_clipOf(tester, _morph)!.bottom, closeTo(700, 0.01));
            first = false;
          }
        });
        expect(frames, greaterThan(5));
      });
    }

    testWidgets('the iOS copy of the cell stays in the viewer, cut to the '
        'band', (tester) async {
      final harness = _harness();
      await harness.pump(
        tester,
        policy: ViewerPolicy.$IOS,
        open: false,
        firstFrameOnly: true,
        surface: _surface(null),
      );
      await tester.pump();
      await tester.pump(_frame);
      expect(_surfaceCopy, findsOneWidget);
      expect(_clipOf(tester, _surfaceCopy)!.bottom, closeTo(700, 0.01));
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('the library picker', () {
    testWidgets('mounts a layer over its grid: a cell under the host\'s '
        'chrome flies there, and the viewer\'s own picture is cut where the '
        'chrome starts', (tester) async {
      final h = PickerHarness();
      await h.pump(tester, chromeOverGrid: const EdgeInsets.only(top: 60));
      final layer = find.descendant(
        of: find.byType(LibraryPicker),
        matching: find.byType(ViewerFlightLayer),
      );
      expect(layer, findsOneWidget);
      final grid = tester.getRect(layer);
      // The first row starts at the grid's top, under the 60 px of chrome.
      expect(tester.getRect(cell(1)).top, lessThan(grid.top + 60));

      await tester.tap(cell(1));
      await tester.pump();
      await tester.pump();
      expect(_morph, findsOneWidget);
      expect(
        _clipOf(tester, _morph)!.top,
        greaterThanOrEqualTo(grid.top + 60 - 0.01),
      );
      expect(find.descendant(of: layer, matching: _copy), findsOneWidget);
      _expectRect(tester.getRect(_copy), tester.getRect(_morph), 'open');
      expect(
        tester.getRect(_copy).top,
        lessThan(grid.top + 60),
        reason: 'the copy shows the part under the chrome',
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(_copy, findsNothing);
      unawaited(
        tester.state<MediaViewerState>(find.byType(MediaViewer)).close(),
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(MediaViewer), findsNothing);
    });
  });
}
