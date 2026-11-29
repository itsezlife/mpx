/// How far up the viewer's bottom controls reach, for a host that keeps its
/// notices above them: the strip and the video's bar while the controls
/// show, nothing while they hide.
///
/// **Seam:** `ViewerController.bottomBar` of a `MediaViewer` over a
/// `FakeGallerySource`.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_ui/mpx_ui.dart';

import 'viewer_harness.dart';

void main() {
  testWidgets('the strip while the controls show, nothing once they hide', (
    tester,
  ) async {
    final harness = ViewerHarness(count: 3);
    final controller = ViewerController();
    addTearDown(controller.dispose);
    await harness.pump(
      tester,
      controller: controller,
      chrome: const ViewerChrome(thumbnails: true),
    );
    await tester.pump();

    final strip = ViewerPolicy.$Android.chrome.stripHeight;
    expect(controller.bottomBar.value, strip);
    expect(
      controller.bottomBar.value,
      viewerSize.height -
          tester.getTopLeft(find.byKey(const ValueKey('mpx-viewer-strip'))).dy,
    );

    controller.controlsVisible = false;
    await tester.pump();
    expect(controller.bottomBar.value, 0);
  });

  testWidgets('a photo alone has no bottom controls', (tester) async {
    final harness = ViewerHarness(count: 1);
    final controller = ViewerController();
    addTearDown(controller.dispose);
    await harness.pump(
      tester,
      controller: controller,
      chrome: const ViewerChrome(thumbnails: true),
    );
    await tester.pump();

    expect(controller.bottomBar.value, 0);
  });

  testWidgets('a video adds its bar', (tester) async {
    final harness = ViewerHarness(
      items: ViewerHarness.videos(1),
      videoDuration: const Duration(seconds: 30),
    );
    final controller = ViewerController();
    addTearDown(controller.dispose);
    await harness.pump(
      tester,
      controller: controller,
      chrome: const ViewerChrome(),
    );
    controller.controlsVisible = true;
    await tester.pump();

    expect(controller.bottomBar.value, ViewerVideoControls.barHeight);
  });

  test('detached, nothing', () {
    final controller = ViewerController();
    addTearDown(controller.dispose);
    expect(controller.bottomBar.value, 0);
  });
}
