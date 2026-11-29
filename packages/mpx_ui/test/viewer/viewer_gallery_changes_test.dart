/// A gallery that changes under an open viewer: items it learns of before
/// the one shown, items it drops, an anchor it learns late, and the strip of
/// the group the item shown is in.
///
/// **Seam:** `MediaViewer` over a `FakeGallerySource` whose items carry ids
/// (`GalleryItem.id`, `GallerySource.indexOf`), with `ViewerChrome.groupOf`
/// for the strip.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_ui/mpx_ui.dart';

import 'viewer_harness.dart';

GalleryItem _item(String id) =>
    GalleryItem(MediaKey.remote(id), id: id, size: const Size(1200, 900));

void main() {
  group('the item shown is kept', () {
    testWidgets('items learnt of before it move it on: the viewer moves '
        'with it, and the surface hides it at its new index', (tester) async {
      final harness = ViewerHarness(items: [_item('b'), _item('c')]);
      final controller = ViewerController();
      addTearDown(controller.dispose);
      final told = <int>[];
      await harness.pump(
        tester,
        controller: controller,
        onIndexChanged: told.add,
      );
      expect(harness.bridge.hidden, {0});

      harness.source
        ..insert(0, _item('a0'))
        ..insert(1, _item('a1'));
      await tester.pump();

      expect(harness.state(tester).index, 2);
      expect(controller.index, 2);
      // Told at each change the gallery notified.
      expect(told, [1, 2]);
      expect(harness.bridge.hidden, {2});
      expect(harness.bridge.covered, {2});
      expect(
        tester.widget<GalleryPager>(find.byType(GalleryPager)).controller!.page,
        2,
      );
      expect(harness.state(tester).isOpen, isTrue);

      // Paging on from there reaches the item after it.
      controller.jumpTo(3);
      await tester.pump();
      expect(harness.source.itemAt(harness.state(tester).index)?.id, 'c');
    });

    testWidgets('the video shown keeps playing on its lease across the '
        'move', (tester) async {
      GalleryItem video(String id) => GalleryItem(
        MediaKey.remote(id),
        id: id,
        kind: GalleryMediaKind.video,
        size: const Size(1200, 900),
      );
      final harness = ViewerHarness(
        items: [video('v')],
        videoDuration: const Duration(seconds: 10),
      );
      await harness.pump(tester);
      final lease = harness.state(tester).videoLease;
      expect(lease, isNotNull);

      harness.source.insert(0, _item('a'));
      await tester.pump();

      expect(harness.state(tester).index, 1);
      expect(harness.state(tester).videoLease, same(lease));
    });

    testWidgets('an item dropped before it moves it back', (tester) async {
      final harness = ViewerHarness(
        items: [_item('a'), _item('b'), _item('c')],
      );
      final controller = ViewerController();
      addTearDown(controller.dispose);
      await harness.pump(tester, controller: controller);
      controller.jumpTo(2);
      await tester.pump();

      harness.source.removeAt(0);
      await tester.pump();

      expect(harness.state(tester).index, 1);
      expect(harness.source.itemAt(1)?.id, 'c');
      expect(harness.bridge.hidden, {1});
    });

    testWidgets('a late anchor: a viewer opened on the item alone moves to '
        'its place once the gallery knows it', (tester) async {
      final harness = ViewerHarness(items: [_item('m')]);
      await harness.pump(tester);
      expect(
        find.byKey(const ValueKey('mpx-viewer-counter')),
        findsNothing,
        reason: 'one item has no counter',
      );

      harness.source.replace([
        for (var i = 0; i < 40; i++) _item('p$i'),
        _item('m'),
        _item('n'),
      ]);
      await tester.pump();

      expect(harness.state(tester).index, 40);
      expect(harness.source.itemAt(40)?.id, 'm');
      expect(harness.bridge.hidden, {40});
    });

    testWidgets('a late anchor while the viewer opens: the morph goes on '
        'from where it was, not from the start', (tester) async {
      final harness = ViewerHarness(items: [_item('m')]);
      await harness.pump(tester, open: false);
      final open = harness.state(tester).policy.openDuration;
      await tester.pump(open ~/ 2);
      // The picture that morphs from the cell to its place.
      final morph = find.byKey(const ValueKey('mpx-viewer-morph'));
      final midway = tester.getRect(morph);
      expect(harness.state(tester).isOpen, isFalse);

      harness.source.replace([
        for (var i = 0; i < 40; i++) _item('p$i'),
        _item('m'),
        _item('n'),
      ]);
      await tester.pump();

      expect(harness.state(tester).index, 40);
      expect(tester.getRect(morph), midway);
      expect(harness.bridge.hidden, {40});

      // The morph ends when it would have: it did not start again.
      await tester.pump(open ~/ 2 + const Duration(milliseconds: 1));
      expect(harness.state(tester).isOpen, isTrue);
    });

    testWidgets('items without ids keep the index: the page shown is the '
        'item there now', (tester) async {
      final harness = ViewerHarness(count: 2);
      await harness.pump(tester);

      harness.source.insert(
        0,
        const GalleryItem(MediaKey.remote('earlier'), size: Size(1200, 900)),
      );
      await tester.pump();

      expect(harness.state(tester).index, 0);
    });

    testWidgets('the item shown dropped: the viewer stays where it is, the '
        'host decides', (tester) async {
      final harness = ViewerHarness(items: [_item('a'), _item('b')]);
      await harness.pump(tester);

      harness.source.removeAt(0);
      await tester.pump();

      expect(harness.state(tester).index, 0);
      expect(harness.state(tester).isOpen, isTrue);
    });
  });

  group('the strip of the group', () {
    Finder thumb(int index) =>
        find.byKey(ValueKey(('mpx-viewer-thumb', index)));
    final strip = find.byKey(const ValueKey('mpx-viewer-strip'));

    // Items 0 and 4 stand alone; 1 to 3 are one group.
    GalleryGroup? groupOf(int index) => switch (index) {
      >= 1 && <= 3 => const GalleryGroup(start: 1, length: 3),
      _ => null,
    };

    testWidgets('shows the thumbnails of the group the item shown is in, '
        'none outside it; an item alone has no strip', (tester) async {
      final harness = ViewerHarness(count: 5);
      final controller = ViewerController();
      addTearDown(controller.dispose);
      await harness.pump(
        tester,
        controller: controller,
        chrome: ViewerChrome(thumbnails: true, groupOf: groupOf),
      );
      expect(strip, findsNothing);

      controller.jumpTo(2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(strip, findsOneWidget);
      // The strip numbers the group's items by their gallery index.
      expect(thumb(1), findsOneWidget);
      expect(thumb(2), findsOneWidget);
      expect(thumb(3), findsOneWidget);
      expect(thumb(0), findsNothing);
      expect(thumb(4), findsNothing);
      expect(
        tester.getCenter(thumb(2)).dx,
        closeTo(tester.getCenter(strip).dx, 0.5),
      );

      controller.jumpTo(4);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(strip, findsNothing);
    });

    testWidgets('a tap on a thumbnail pages to that item of the gallery', (
      tester,
    ) async {
      final harness = ViewerHarness(count: 5);
      final controller = ViewerController();
      addTearDown(controller.dispose);
      await harness.pump(
        tester,
        controller: controller,
        chrome: ViewerChrome(thumbnails: true, groupOf: groupOf),
      );
      controller.jumpTo(1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(thumb(3));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(harness.state(tester).index, 3);
    });

    testWidgets('without groupOf the strip covers the whole gallery', (
      tester,
    ) async {
      final harness = ViewerHarness(count: 5);
      await harness.pump(tester, chrome: const ViewerChrome(thumbnails: true));
      await tester.pump(const Duration(milliseconds: 400));

      expect(thumb(0), findsOneWidget);
      expect(thumb(4), findsOneWidget);
    });
  });
}
