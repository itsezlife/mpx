import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../render_fixtures.dart';

/// Shows a canvas at 400 x 400 in the middle of the test's screen, and reads
/// what it paints.
extension CanvasHarness on WidgetTester {
  static const _shot = ValueKey('shot');

  /// The four quarters of 80 x 60 as a preview.
  Future<EditPreview> preview({EditRecipe? recipe}) async {
    final image = RenderFixtures.quarters();
    addTearDown(image.dispose);
    final preview = (await runAsync(
      () => EditPreview.load(
        EditSource.image(image),
        recipe: recipe,
        maxSide: 80,
      ),
    ))!;
    addTearDown(preview.dispose);
    return preview;
  }

  /// Mounts [canvas] and lets it be laid out; in its first frame it is not,
  /// without [settles].
  Future<void> show(
    Widget canvas, {
    bool disableAnimations = false,
    bool settles = true,
    Size size = const Size(400, 400),
  }) async {
    await pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: disableAnimations),
          child: Center(
            child: RepaintBoundary(
              key: _shot,
              child: SizedBox.fromSize(size: size, child: canvas),
            ),
          ),
        ),
      ),
    );
    if (settles) await pump();
  }

  /// A place of the canvas on the screen.
  Offset at(double x, double y) => getTopLeft(find.byKey(_shot)) + Offset(x, y);

  /// What the canvas painted, one pixel for one logical pixel.
  Future<PixelImage> shot() async {
    final boundary = renderObject<RenderRepaintBoundary>(find.byKey(_shot));
    return (await runAsync(() async {
      final image = await boundary.toImage();
      try {
        return await PixelImage.read(image);
      } finally {
        image.dispose();
      }
    }))!;
  }
}
