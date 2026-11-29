import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_ui/mpx_ui.dart';
import 'package:mpx_ui/testing.dart';

import 'viewer_harness.dart';

const _android = ViewerPolicy.$Android;

void main() {
  group('policy', () {
    test('the Android default values', () {
      expect(_android.openDuration, const Duration(milliseconds: 200));
      expect(_android.closeDuration, const Duration(milliseconds: 200));
      expect(_android.backdropScale, 0.1);
      expect(_android.dismissFraction, 1 / 6);
      // Either way: the drag's absolute offset is read.
      expect(_android.dismissDownOnly, isFalse);
      expect(_android.backgroundOpacityFloor, 127 / 255);
      expect(_android.settleDuration, const Duration(milliseconds: 250));
      expect(_android.doubleTapZoom, 3);
      expect(_android.minZoom, 1);
      expect(_android.maxZoom, 3);
      expect(_android.pageGap, 15);
      expect(_android.video.autoHide, const Duration(milliseconds: 3000));
    });

    test('a dismiss drag starts at 30 px, twice as vertical as wide', () {
      expect(_android.startsDismiss(0, 29), isFalse);
      expect(_android.startsDismiss(0, 30), isTrue);
      expect(_android.startsDismiss(15, 30), isFalse);
      expect(_android.startsDismiss(14, 30), isTrue);
      expect(_android.startsDismiss(0, -30), isTrue);
    });

    test('dismisses past a sixth of the height either way, no velocity', () {
      expect(_android.dismisses(133, 800), isFalse);
      expect(_android.dismisses(134, 800), isTrue);
      expect(_android.dismisses(-134, 800), isTrue);
      expect(_android.dismisses(20, 800, velocity: 5000), isFalse);
    });

    test('the background fades over a quarter of the width to 127', () {
      expect(_android.backgroundOpacityAt(0, 400), 1);
      expect(_android.backgroundOpacityAt(50, 400), 0.5 + 0.0);
      expect(_android.backgroundOpacityAt(400, 400), 127 / 255);
    });

    test('a pinch settles within 1x to 3x', () {
      expect(_android.settleZoom(0.4), 1);
      expect(_android.settleZoom(2), 2);
      expect(_android.settleZoom(5), 3);
    });
  });

  group('open', () {
    testWidgets('morphs from the origin to the fitted picture in 200 ms', (
      tester,
    ) async {
      final harness = ViewerHarness();
      await harness.pump(tester, open: false);

      expect(harness.morphRect(tester), originRect);
      expect(harness.bridge.hidden, {0});
      expect(harness.state(tester).backgroundOpacity, 0);

      await tester.pump(const Duration(milliseconds: 100));
      final halfway = harness.morphRect(tester);
      expect(halfway.top, inExclusiveRange(fittedRect.top, originRect.top));
      expect(harness.state(tester).backgroundOpacity, inExclusiveRange(0, 1));

      await tester.pump(const Duration(milliseconds: 101));
      expect(harness.state(tester).isOpen, isTrue);
      expect(harness.state(tester).backgroundOpacity, 1);
      expect(tester.getRect(find.byType(ViewerPhotoPage)).height, 800);
      expect(harness.backdrop.last, closeTo(1.1, 1e-9));
    });

    testWidgets('holds every other surface and the preloads while the open '
        'and the close morph run, never the item that morphs', (tester) async {
      final harness = ViewerHarness();
      // A cell of another item under the viewer, playing.
      final other = harness.scope.attach(
        photoKey(2),
        const AssetSpec(pixelWidth: 64, pixelHeight: 64),
        const AssetProfile(animate: true),
      );
      final item = harness.scope.attach(
        photoKey(0),
        const AssetSpec(pixelWidth: 64, pixelHeight: 64),
        const AssetProfile(animate: true),
      );
      addTearDown(other.detach);
      addTearDown(item.detach);
      for (final key in [photoKey(2), photoKey(0)]) {
        harness.producer
            .attemptsFor(
              AssetRequest(
                key,
                const AssetSpec(pixelWidth: 64, pixelHeight: 64),
              ),
            )
            .last
            .advance(
              AssetStage.full,
              tier: AssetTier.animated,
              frames: List.filled(10, const Duration(milliseconds: 100)),
            );
      }
      void paint() {
        for (final binding in [other, item]) {
          binding.paint(
            ui.Canvas(ui.PictureRecorder()),
            const Rect.fromLTWH(0, 0, 8, 8),
          );
        }
      }

      paint();
      await harness.pump(tester, open: false);
      await tester.pump(const Duration(milliseconds: 50));
      paint();

      expect(harness.scope.isBackgroundHeld, isTrue);
      expect(other.isPlaying, isFalse);
      expect(item.isPlaying, isTrue);
      expect(harness.producer.preloadsHeld, isTrue);

      await tester.pump(const Duration(milliseconds: 200));
      paint();
      expect(harness.state(tester).isOpen, isTrue);
      expect(harness.scope.isBackgroundHeld, isFalse);
      expect(other.isPlaying, isTrue);
      expect(harness.producer.preloadsHeld, isFalse);

      unawaited(harness.state(tester).close());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      paint();
      expect(harness.scope.isBackgroundHeld, isTrue);
      expect(other.isPlaying, isFalse);

      await tester.pump(const Duration(milliseconds: 300));
      paint();
      expect(harness.closed, 1);
      expect(harness.scope.isBackgroundHeld, isFalse);
      expect(other.isPlaying, isTrue);
    });

    testWidgets('asks the source around the item it opens on', (tester) async {
      final harness = ViewerHarness();
      await harness.pump(tester);

      expect(harness.source.requests, [0]);
    });

    testWidgets('without an origin it fades in where it rests', (tester) async {
      final harness = ViewerHarness();
      harness.bridge.origins.clear();
      await harness.pump(tester, open: false);

      expect(harness.morphRect(tester), fittedRect);
    });
  });

  testWidgets('closed, the viewer draws no picture over the origin it '
      'landed on, while its route goes', (tester) async {
    final harness = ViewerHarness();
    await harness.pump(tester);

    unawaited(harness.state(tester).close());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(harness.closed, 1);
    expect(find.byKey(const ValueKey('mpx-viewer-morph')), findsNothing);
    expect(find.byType(AssetView), findsNothing);
  });

  group('origin frames', () {
    testWidgets('are owned by the viewer and freed with the pages', (
      tester,
    ) async {
      final harness = ViewerHarness(count: 5);
      final controller = ViewerController();
      addTearDown(controller.dispose);
      for (var i = 0; i < 5; i++) {
        harness.bridge.frames[i] = _image();
      }
      addTearDown(() {
        for (final frame in harness.bridge.frames.values) {
          frame.dispose();
        }
      });
      await harness.pump(tester, controller: controller);
      for (final index in [1, 2, 3]) {
        controller.jumpTo(index);
        await tester.pump();
      }

      // Pages 0 and 1 are out of reach of page 3: their pictures are gone;
      // 2 and 3 keep theirs.
      final handed = harness.bridge.handedFrames;
      expect({for (final (index, _) in handed) index}, containsAll([0, 3]));
      for (final (index, frame) in handed) {
        expect(frame.debugDisposed, index < 2, reason: 'frame of $index');
      }

      await tester.pumpWidget(const SizedBox());
      for (final (index, frame) in handed) {
        expect(frame.debugDisposed, isTrue, reason: 'frame of $index');
      }
    });
  });

  group('a page with nothing to show', () {
    testWidgets('of an item not loaded yet is the black page, no box', (
      tester,
    ) async {
      final harness = ViewerHarness(loaded: {0});
      final controller = ViewerController();
      addTearDown(controller.dispose);
      await harness.pump(tester, controller: controller);

      controller.jumpTo(1);
      await tester.pump();

      expect(
        find.descendant(
          of: find.byType(PageView),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is ColoredBox &&
                widget.color == const ViewerTokens().placeholder,
          ),
        ),
        findsNothing,
      );
    });

    testWidgets('of a video whose loop failed paints nothing', (tester) async {
      final harness = ViewerHarness(
        items: ViewerHarness.videos(2),
        videoDuration: const Duration(minutes: 1),
        // No player shows a frame: a page paged away from keeps one.
        autoFirstFrame: false,
      );
      final controller = ViewerController();
      addTearDown(controller.dispose);
      await harness.pump(tester, controller: controller);
      controller.jumpTo(1);
      await tester.pump();
      controller.jumpTo(0);
      await tester.pump();

      for (final attempt in harness.producer.attempts) {
        if (attempt.request.key == videoKey(1)) {
          attempt.fail(StateError('this build cannot read the codec'));
        }
      }
      controller.jumpTo(1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final loop = find.byWidgetPredicate(
        (widget) => widget is AssetView && widget.content == videoKey(1),
      );
      expect(loop, findsOneWidget);
      expect(tester.renderObject(loop), paintsNothing);
    });
  });

  group('the origin frame', () {
    // Whether a paint of the viewer draws [frame] or a clone of it.
    PaintPattern drawsFrame(ui.Image frame) =>
        paints..something((method, arguments) {
          if (method != #drawImageRect) return false;
          final image = arguments.first as ui.Image;
          return image.isCloneOf(frame);
        });

    testWidgets('stands in until the content shows, then is gone: content '
        'with transparency never shows it beneath', (tester) async {
      final harness = ViewerHarness();
      final frame = _image();
      addTearDown(frame.dispose);
      harness.bridge.frames[0] = frame;
      await harness.pump(tester);

      expect(find.byType(MediaViewer), drawsFrame(frame));

      harness.producer
          .attemptsFor(
            AssetRequest(
              photoKey(0),
              harness.producer.attempts.first.request.spec,
            ),
          )
          .single
          .advance(AssetStage.full);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(MediaViewer), isNot(drawsFrame(frame)));
    });
  });

  group('the morph', () {
    testWidgets('runs between the picture as the origin shows it and the '
        'picture fitted, at the content\'s own proportion', (tester) async {
      // A square tile that shows a 16:9 clip whole, with no size known for
      // the item: the proportion comes from the decoded picture.
      final harness = ViewerHarness(
        items: [GalleryItem(photoKey(0), kind: GalleryMediaKind.animation)],
      );
      harness.bridge.origins[0] = const GalleryOrigin(
        rect: Rect.fromLTWH(20, 600, 100, 100),
        fit: BoxFit.contain,
      );
      harness.cardLoop(
        photoKey(0),
        List.filled(10, const Duration(milliseconds: 100)),
        pictureSize: const Size(1600, 900),
      );
      await harness.pump(tester, open: false);

      final from = harness.morphRect(tester);
      expect(from.left, closeTo(20, 0.01));
      expect(from.width, closeTo(100, 0.01));
      expect(from.height, closeTo(56.25, 0.01));
      expect(from.center.dy, closeTo(650, 0.01));

      await tester.pump(const Duration(milliseconds: 100));
      final halfway = harness.morphRect(tester);
      expect(halfway.width / halfway.height, closeTo(16 / 9, 0.01));

      await tester.pump(const Duration(milliseconds: 101));
      final to = tester.getRect(find.byType(ViewerPhotoPage));
      expect(harness.state(tester).isOpen, isTrue);
      expect(to.width, 400);
      expect(
        tester.getSize(find.byType(AssetView)).aspectRatio,
        closeTo(16 / 9, 0.01),
      );
    });
  });

  group('the morph\'s layers', () {
    testWidgets('a video\'s picture and its player share one box and one '
        'fit, opening and closing', (tester) async {
      final harness = ViewerHarness(
        items: ViewerHarness.videos(1),
        videoDuration: const Duration(seconds: 60),
      );
      await harness.pump(tester, open: false);

      void sameBox() {
        final content = tester.getRect(find.byType(AssetView));
        final player = tester.getRect(find.byType(PlayerView));
        expect(player.topLeft.dx, closeTo(content.left, 0.01));
        expect(player.topLeft.dy, closeTo(content.top, 0.01));
        expect(player.size.width, closeTo(content.width, 0.01));
        expect(player.size.height, closeTo(content.height, 0.01));
        expect(
          tester.widget<PlayerView>(find.byType(PlayerView)).fit,
          BoxFit.cover,
        );
      }

      await tester.pump(const Duration(milliseconds: 100));
      sameBox();
      await tester.pump(const Duration(milliseconds: 150));
      sameBox();

      // The player plays on: it moves from frame to frame.
      for (var i = 0; i < 5; i++) {
        harness.engine(0).advance(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 200));
      unawaited(harness.state(tester).close());
      await tester.pump(const Duration(milliseconds: 100));
      sameBox();
      // Only the player is painted once it shows: one layer at the edge.
      final picture = tester.widget<Opacity>(
        find
            .ancestor(
              of: find.byType(AssetView),
              matching: find.byType(Opacity),
            )
            .first,
      );
      expect(picture.opacity, 0);
    });

    testWidgets('a tile that shows the picture whole gives the morph only '
        'the picture part of its frame', (tester) async {
      final harness = ViewerHarness(
        items: [
          GalleryItem(
            photoKey(0),
            kind: GalleryMediaKind.animation,
            size: const Size(1600, 900),
          ),
        ],
      );
      harness.bridge.origins[0] = const GalleryOrigin(
        rect: Rect.fromLTWH(20, 600, 100, 100),
        fit: BoxFit.contain,
      );
      final frame = _square(100);
      addTearDown(frame.dispose);
      harness.bridge.frames[0] = frame;
      await harness.pump(tester, open: false);

      final box = tester.getSize(find.byType(AssetView));
      expect(
        find.byType(AssetView),
        paints..something((method, arguments) {
          if (method != #drawImageRect) return false;
          final image = arguments[0] as ui.Image;
          if (!image.isCloneOf(frame)) return false;
          final source = arguments[1] as Rect;
          final destination = arguments[2] as Rect;
          // The 16:9 band of the square frame, onto the whole box.
          return (source.top - 21.875).abs() < 0.01 &&
              (source.height - 56.25).abs() < 0.01 &&
              source.width == 100 &&
              (destination.width - box.width).abs() < 0.01 &&
              (destination.height - box.height).abs() < 0.01;
        }),
      );
    });
  });

  group('an animation', () {
    testWidgets('draws the surface\'s own entry: one decode, one playback in '
        'two places', (tester) async {
      final harness = ViewerHarness(
        items: [
          GalleryItem(
            photoKey(0),
            kind: GalleryMediaKind.animation,
            size: const Size(1200, 900),
          ),
        ],
      );
      final card = harness.cardLoop(
        photoKey(0),
        List.filled(10, const Duration(milliseconds: 100)),
      );

      await harness.pump(tester);

      expect(harness.producer.attempts, hasLength(1));
      expect(card.paints, isNotEmpty);
    });

    GalleryItem animation() => GalleryItem(
      photoKey(0),
      kind: GalleryMediaKind.animation,
      size: const Size(1200, 900),
    );

    testWidgets('with a restart, the shared playback starts over as the '
        'viewer opens and as it closes', (tester) async {
      final harness = ViewerHarness(items: [animation()]);
      final card = harness.cardLoop(
        photoKey(0),
        List.filled(10, const Duration(milliseconds: 100)),
      );

      await harness.pump(
        tester,
        policy: ViewerHarness.android(loopOpen: ViewerLoopOpen.restart),
      );
      expect(harness.producer.attempts, hasLength(1));
      expect(card.seeks, [Duration.zero]);

      unawaited(harness.state(tester).close());
      await tester.pump(const Duration(milliseconds: 300));
      expect(card.seeks, [Duration.zero, Duration.zero]);
    });

    testWidgets('with its own playback, the page decodes one of its own and '
        'leaves the origin\'s alone', (tester) async {
      final harness = ViewerHarness(items: [animation()]);
      final card = harness.cardLoop(
        photoKey(0),
        List.filled(10, const Duration(milliseconds: 100)),
      );

      await harness.pump(
        tester,
        policy: ViewerHarness.android(loopOpen: ViewerLoopOpen.own),
      );

      expect(harness.producer.attempts, hasLength(2));
      expect(card.seeks, isEmpty);
    });
  });

  group('rebuilt', () {
    testWidgets('with a new source and bridge, moves to them', (tester) async {
      final harness = ViewerHarness();
      final first = _SpySource(harness.source);
      final second = _SpySource(
        FakeGallerySource([
          for (var i = 0; i < 5; i++)
            GalleryItem(photoKey(i), size: const Size(1200, 900)),
        ]),
      );
      addTearDown(second.inner.dispose);
      final bridge = FakeOriginBridge();
      tester.view.physicalSize = viewerSize;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(() {
        harness.scope.dispose();
        harness.clock.dispose();
        harness.source.dispose();
      });
      Future<void> pumpOn(GallerySource source, OriginBridge bridge) =>
          tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: MediaViewer(
                source: source,
                initialIndex: 0,
                bridge: bridge,
                scope: harness.scope,
              ),
            ),
          );
      await pumpOn(first, harness.bridge);
      await tester.pump();
      expect(harness.bridge.hidden, {0});

      await pumpOn(second, bridge);

      expect(first.listeners, isEmpty);
      expect(second.listeners, hasLength(1));
      expect(second.inner.requests, [0]);
      expect(harness.bridge.hidden, isEmpty);
      expect(bridge.hidden, {0});

      await tester.pumpWidget(const SizedBox());
      expect(second.listeners, isEmpty);
      expect(bridge.hidden, isEmpty);
    });
  });

  group('dismiss', () {
    Future<TestGesture> dragDown(WidgetTester tester, double after) async {
      final gesture = await tester.startGesture(const Offset(200, 400));
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      await gesture.moveBy(Offset(0, after));
      await tester.pump();
      return gesture;
    }

    testWidgets('a drag below a sixth of the height springs back', (
      tester,
    ) async {
      final harness = ViewerHarness();
      await harness.pump(tester);

      // The 40 px that decided the dismiss are swallowed: 30 + 100 follow.
      final gesture = await dragDown(tester, 100);
      expect(harness.state(tester).dragOffset, 130);
      expect(harness.backdrop.last, lessThan(1.1));

      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 251));

      expect(harness.state(tester).dragOffset, 0);
      expect(harness.state(tester).isOpen, isTrue);
      expect(harness.closed, 0);
    });

    testWidgets('the background never drops below its floor', (tester) async {
      final harness = ViewerHarness();
      await harness.pump(tester);

      final gesture = await dragDown(tester, 120);

      expect(harness.state(tester).backgroundOpacity, 127 / 255);
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('a drag past a sixth of the height closes onto the origin', (
      tester,
    ) async {
      final harness = ViewerHarness();
      await harness.pump(tester);

      final gesture = await dragDown(tester, 140);
      await gesture.up();
      await tester.pump();
      expect(harness.morphRect(tester).top, fittedRect.top + 170);

      await tester.pump(const Duration(milliseconds: 201));

      expect(harness.closed, 1);
      expect(harness.bridge.hidden, isEmpty);
    });

    testWidgets('an upward drag past a sixth closes too', (tester) async {
      final harness = ViewerHarness();
      await harness.pump(tester);

      final gesture = await tester.startGesture(const Offset(200, 600));
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -140));
      await tester.pump();
      expect(harness.state(tester).dragOffset, -140);
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(harness.closed, 1);
    });

    testWidgets('a policy that dismisses downward only holds an upward drag', (
      tester,
    ) async {
      final harness = ViewerHarness();
      await harness.pump(
        tester,
        policy: _android.copyWith(dismissDownOnly: true),
      );

      final gesture = await tester.startGesture(const Offset(200, 600));
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -260));
      await tester.pump();
      expect(harness.state(tester).dragOffset, 0);
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 300));

      expect(harness.closed, 0);
    });

    testWidgets('without an origin the picture slides off the way it went', (
      tester,
    ) async {
      final harness = ViewerHarness();
      await harness.pump(tester);
      harness.bridge.origins.clear();

      final gesture = await dragDown(tester, 200);
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(harness.morphRect(tester).top, greaterThan(fittedRect.top + 200));
      await tester.pump(const Duration(milliseconds: 101));
      expect(harness.closed, 1);
    });

    testWidgets('the cell hidden on the surface follows the page', (
      tester,
    ) async {
      final harness = ViewerHarness();
      harness.bridge.origins[1] = const GalleryOrigin(rect: originRect);
      await harness.pump(tester);
      expect(harness.bridge.hidden, {0});

      await tester.fling(
        find.byType(ViewerPhotoPage),
        const Offset(-300, 0),
        1000,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // The cell of the item left shows again and the one the viewer is on
      // is empty: dragged to close, the picture is over an empty place, not
      // over its own twin.
      expect(harness.state(tester).index, 1);
      expect(harness.bridge.hidden, {1});
    });

    testWidgets('closing while zoomed flies from the zoomed picture, as it '
        'is drawn, not from the fitted one', (tester) async {
      final harness = ViewerHarness();
      await harness.pump(tester);
      // Double tap zooms to 3x around the picture's centre.
      await tester.tapAt(const Offset(200, 400));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(const Offset(200, 400));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(harness.page(tester).zoom, 3);

      unawaited(harness.state(tester).close());
      await tester.pump();

      // The first frame of the close is the picture as it showed: 3x the
      // fitted size about the same centre.
      final start = harness.morphRect(tester);
      expect(start.center.dx, closeTo(fittedRect.center.dx, 0.5));
      expect(start.center.dy, closeTo(fittedRect.center.dy, 0.5));
      expect(start.width, closeTo(fittedRect.width * 3, 0.5));
      expect(start.height, closeTo(fittedRect.height * 3, 0.5));

      // And it comes down to the origin in one motion.
      await tester.pump(const Duration(milliseconds: 100));
      expect(harness.morphRect(tester).width, lessThan(start.width));
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('closing on another item reveals its origin first', (
      tester,
    ) async {
      final harness = ViewerHarness();
      harness.bridge.origins[1] = const GalleryOrigin(rect: originRect);
      await harness.pump(tester);

      await tester.fling(
        find.byType(ViewerPhotoPage),
        const Offset(-300, 0),
        1000,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(harness.state(tester).index, 1);

      final closing = harness.state(tester).close();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 201));
      await closing;

      expect(harness.bridge.revealed, [1]);
      expect(harness.bridge.hideCalls, [
        (0, true),
        (0, false),
        (1, true),
        (1, false),
      ]);
      expect(harness.closed, 1);
    });
  });

  group('zoom', () {
    Future<void> doubleTap(WidgetTester tester, Offset at) async {
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(at);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 251));
    }

    testWidgets('double tap zooms 3x around the tap, again back to 1x', (
      tester,
    ) async {
      final harness = ViewerHarness();
      await harness.pump(tester);

      await doubleTap(tester, const Offset(250, 400));
      expect(harness.page(tester).zoom, 3);
      // The point 50 px right of the centre stays under the finger.
      expect(harness.page(tester).pan, const Offset(-100, 0));

      await doubleTap(tester, const Offset(250, 400));
      expect(harness.page(tester).zoom, 1);
      expect(harness.page(tester).pan, Offset.zero);
    });

    testWidgets('a pinch past 3x settles at 3x', (tester) async {
      final harness = ViewerHarness();
      await harness.pump(tester);

      final a = await tester.startGesture(const Offset(180, 400));
      final b = await tester.startGesture(const Offset(220, 400));
      // The first step wins the arena; the scale counts from there.
      await a.moveTo(const Offset(140, 400));
      await tester.pump();
      await a.moveTo(const Offset(20, 400));
      await b.moveTo(const Offset(380, 400));
      await tester.pump();
      expect(harness.page(tester).zoom, greaterThan(3));

      await a.up();
      await b.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 251));

      expect(harness.page(tester).zoom, 3);
    });

    testWidgets('a pinch below 1x settles back at 1x', (tester) async {
      final harness = ViewerHarness();
      await harness.pump(tester);

      final a = await tester.startGesture(const Offset(100, 400));
      final b = await tester.startGesture(const Offset(300, 400));
      await a.moveTo(const Offset(140, 400));
      await tester.pump();
      await a.moveTo(const Offset(180, 400));
      await b.moveTo(const Offset(220, 400));
      await tester.pump();
      expect(harness.page(tester).zoom, lessThan(1));

      await a.up();
      await b.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 251));

      expect(harness.page(tester).zoom, 1);
    });

    testWidgets('a zoomed picture does not page', (tester) async {
      final harness = ViewerHarness();
      await harness.pump(tester);
      await doubleTap(tester, const Offset(200, 400));

      await tester.fling(
        find.byType(ViewerPhotoPage),
        const Offset(-300, 0),
        1000,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(harness.state(tester).index, 0);
    });
  });
}

/// A source that records who listens to it.
final class _SpySource implements GallerySource {
  _SpySource(this.inner);

  final FakeGallerySource inner;
  final List<VoidCallback> listeners = [];

  @override
  int get count => inner.count;

  @override
  GalleryItem? itemAt(int index) => inner.itemAt(index);

  @override
  void loadAround(int index) => inner.loadAround(index);

  @override
  int? indexOf(Object id) => inner.indexOf(id);

  @override
  void addListener(VoidCallback listener) => listeners.add(listener);

  @override
  void removeListener(VoidCallback listener) => listeners.remove(listener);
}

ui.Image _square(int side) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawPaint(Paint());
  final picture = recorder.endRecording();
  final image = picture.toImageSync(side, side);
  picture.dispose();
  return image;
}

ui.Image _image() {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawPaint(Paint());
  final picture = recorder.endRecording();
  final image = picture.toImageSync(4, 3);
  picture.dispose();
  return image;
}
