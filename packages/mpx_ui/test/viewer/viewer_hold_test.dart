import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_ui/mpx_ui.dart';

import 'viewer_harness.dart';

void main() {
  late ViewerHarness harness;
  late ViewerController controller;
  late int backs;

  Future<void> open(
    WidgetTester tester, {
    ViewerPolicy policy = ViewerPolicy.$Android,
  }) async {
    harness = ViewerHarness(count: 3);
    controller = ViewerController();
    backs = 0;
    addTearDown(controller.dispose);
    await harness.pump(tester, controller: controller, policy: policy);
  }

  bool hold() => controller.hold(onBack: () => backs++);

  Future<void> frames(WidgetTester tester, [int count = 20]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('held, it neither pages, nor dismisses, nor zooms', (
    tester,
  ) async {
    await open(tester);
    expect(hold(), isTrue);
    expect(hold(), isFalse, reason: 'held already');
    await tester.pump();
    final viewer = find.byType(MediaViewer);
    await tester.drag(viewer, const Offset(-300, 0), warnIfMissed: false);
    await frames(tester);
    expect(controller.index, 0);
    await tester.drag(viewer, const Offset(0, 400), warnIfMissed: false);
    await frames(tester);
    expect(controller.isOpen, isTrue);
    expect(harness.state(tester).dragOffset, 0);
    await tester.tap(viewer, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(viewer, warnIfMissed: false);
    await frames(tester);
    expect(harness.page(tester).zoom, 1);
    controller.jumpTo(2);
    await frames(tester);
    expect(controller.index, 0);

    controller.release();
    await tester.pump();
    controller.jumpTo(2);
    await frames(tester);
    expect(controller.index, 2);
  });

  testWidgets('held, what would close it goes to the host', (tester) async {
    await open(tester);
    hold();
    await controller.close();
    expect(backs, 1);
    await frames(tester);
    expect(controller.isOpen, isTrue);
    controller.release();
    // Not awaited: it runs as the test pumps.
    // ignore: unawaited_futures
    controller.close();
    await frames(tester);
    expect(harness.closed, 1);
    expect(backs, 1);
  });

  testWidgets('held, the keys and the wheel do nothing but Escape', (
    tester,
  ) async {
    await open(tester, policy: ViewerPolicy.$Desktop);
    hold();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(find.byType(MediaViewer)),
        scrollDelta: const Offset(0, 120),
      ),
    );
    await frames(tester);
    expect(controller.index, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(backs, 1);
    expect(controller.isOpen, isTrue);
    controller.release();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await frames(tester);
    expect(controller.index, 1, reason: 'it has the keys again');
  });

  testWidgets('a zoomed picture goes back to rest first', (tester) async {
    await open(tester);
    harness.page(tester).zoomTo(3);
    await frames(tester);
    expect(harness.page(tester).zoom, 3);
    hold();
    var isAtRest = false;
    // ignore: unawaited_futures
    controller.whenAtRest().then((_) => isAtRest = true);
    await tester.pump(const Duration(milliseconds: 16));
    expect(isAtRest, isFalse);
    await frames(tester);
    expect(isAtRest, isTrue);
    expect(harness.page(tester).zoom, 1);
  });

  testWidgets('it is not held while it opens, is dragged or pages', (
    tester,
  ) async {
    harness = ViewerHarness(count: 3);
    controller = ViewerController();
    addTearDown(controller.dispose);
    backs = 0;
    await harness.pump(tester, controller: controller, open: false);
    expect(hold(), isFalse, reason: 'opening');
    await frames(tester);
    final center = tester.getCenter(find.byType(MediaViewer));
    final drag = await tester.startGesture(center);
    await drag.moveBy(const Offset(0, 60));
    await drag.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(hold(), isFalse, reason: 'dragged');
    await drag.moveBy(const Offset(0, -120));
    await drag.up();
    await frames(tester);
    // ignore: unawaited_futures
    controller.animateTo(1);
    await tester.pump(const Duration(milliseconds: 50));
    expect(hold(), isFalse, reason: 'paging');
    await frames(tester);
    expect(hold(), isTrue);
  });

  group('a picture prepared', () {
    const next = GalleryItem(MediaKey.external('next'), size: Size(1200, 900));

    testWidgets('is asked for as the page draws it, and waited for', (
      tester,
    ) async {
      await open(tester);
      final shown = harness.producer.attempts.first.request.spec;
      var isReady = false;
      // ignore: unawaited_futures
      controller.prepare(next).then((_) => isReady = true);
      await tester.pump();
      final attempt = harness.producer.last;
      expect(attempt.request.key, next.key);
      expect(attempt.request.spec, shown);
      expect(isReady, isFalse);
      attempt.advance(AssetStage.full);
      await tester.pump();
      expect(isReady, isTrue);
    });

    testWidgets('is waited for only so long', (tester) async {
      await open(tester);
      var isReady = false;
      // ignore: unawaited_futures
      controller.prepare(next).then((_) => isReady = true);
      await tester.pump(const Duration(milliseconds: 900));
      expect(isReady, isFalse);
      await tester.pump(const Duration(milliseconds: 200));
      expect(isReady, isTrue);
    });

    testWidgets('goes with the viewer', (tester) async {
      await open(tester);
      var isReady = false;
      // ignore: unawaited_futures
      controller.prepare(next).then((_) => isReady = true);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(isReady, isTrue);
      expect(harness.producer.last.isCancelled, isTrue);
    });
  });
}
