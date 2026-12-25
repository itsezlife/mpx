/// A back steps out of one thing at a time: what the viewer has open over
/// the picture first, then the viewer.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_ui/mpx_ui.dart';

import 'viewer_harness.dart';

/// How a user goes back, and the policy that hears it.
enum _Way {
  systemBack(ViewerPolicy.$Android),
  escape(ViewerPolicy.$Desktop);

  const _Way(this.policy);

  final ViewerPolicy policy;

  Future<void> go(WidgetTester tester) => switch (this) {
    systemBack => tester.binding.handlePopRoute(),
    escape => tester.sendKeyEvent(LogicalKeyboardKey.escape),
  };
}

void main() {
  final more = find.byKey(const ValueKey('mpx-viewer-more'));
  final menu = find.byKey(const ValueKey('mpx-viewer-menu'));
  final settings = find.byKey(const ValueKey('mpx-viewer-settings'));
  final panel = find.byKey(const ValueKey('mpx-viewer-settings-panel'));

  final chrome = ViewerChrome(
    actions: (index, item) => [ViewerAction(label: 'Save', onSelected: (_) {})],
  );

  Future<ViewerHarness> open(
    WidgetTester tester,
    _Way way, {
    bool video = false,
  }) async {
    final harness = video
        ? ViewerHarness(
            items: ViewerHarness.videos(1),
            videoDuration: const Duration(seconds: 60),
          )
        : ViewerHarness();
    await harness.pump(
      tester,
      policy: way.policy,
      chrome: chrome,
      surface: ViewerHarness.onRoute,
    );
    return harness;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  for (final way in _Way.values) {
    group(way.name, () {
      testWidgets('closes the viewer when nothing is open over it', (
        tester,
      ) async {
        final harness = await open(tester, way);
        await way.go(tester);
        await settle(tester);
        expect(harness.closed, 1);
      });

      testWidgets('closes the open menu alone, the next one the viewer', (
        tester,
      ) async {
        final harness = await open(tester, way);
        await tester.tap(more);
        await tester.pump();
        expect(menu, findsOneWidget);

        await way.go(tester);
        await settle(tester);
        expect(menu, findsNothing);
        expect(harness.closed, 0);
        expect(harness.state(tester).isOpen, isTrue);
        expect(harness.state(tester).controlsVisible, isTrue);

        await way.go(tester);
        await settle(tester);
        expect(harness.closed, 1);
      });

      testWidgets('a burst of two with no frame between closes the menu, '
          'then the viewer', (tester) async {
        final harness = await open(tester, way);
        await tester.tap(more);
        await tester.pump();

        await way.go(tester);
        await way.go(tester);
        await settle(tester);
        expect(menu, findsNothing);
        expect(harness.closed, 1);
      });

      testWidgets('closes the open settings panel alone, then the viewer', (
        tester,
      ) async {
        final harness = await open(tester, way, video: true);
        await tester.tap(settings);
        await settle(tester);
        expect(panel, findsOneWidget);

        await way.go(tester);
        await settle(tester);
        expect(panel, findsNothing);
        expect(harness.closed, 0);

        await way.go(tester);
        await settle(tester);
        expect(harness.closed, 1);
      });
    });
  }
}
