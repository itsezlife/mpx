import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../render/render_fixtures.dart';
import 'skin_finders.dart';

/// The avatar scenarios as a host opens them, down to the file they write.
final class _Avatar {
  _Avatar(this.tester, this.scenario, this.platform, {this.width = 390});

  final WidgetTester tester;
  final EditScenario scenario;
  final EditPlatform platform;
  final double width;
  final FakeEditFiles files = FakeEditFiles();

  /// Opens the photo of four quarters, [scale] times 80 × 60, presses [taps]
  /// and Done.
  Future<EditResult?> edit({
    double scale = 1,
    List<String> taps = const [],
    EditResult? saved,
  }) async {
    tester.view
      ..physicalSize = Size(width, 780)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final image = RenderFixtures.quarters(scale: scale);
    addTearDown(image.dispose);
    late BuildContext host;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            host = context;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    final environment = EditEnvironment(
      platform: platform,
      width: EditWidthClass.fromWidth(width),
      input: EditInputClass.touch,
    );
    EditResult? result;
    unawaited(
      MediaEditor.open(
        host,
        item: EditItem.photo(EditSource.image(image)),
        scenario: scenario,
        files: files,
        encoder: FakePixelEncoder(),
        saved: saved?.encoded,
        settings: saved?.settings ?? const ExportSettings(),
        policy: (_) => EditPolicy.forEnvironment(environment),
      ).then((made) => result = made),
    );
    await _work();
    for (final label in taps) {
      await tester.tap(findPress(label).hitTestable());
      await tester.pumpAndSettle();
    }
    await tester.tap(findPress('Done').hitTestable());
    await _work();
    expect(find.byType(EditSurface), findsNothing);
    return result;
  }

  /// The colours of the corners in the file of [result], line by line.
  String corners(EditResult result) {
    final pixels = FakePixelEncoder.decode(files.files[result.stillFile]!);
    final MediaDimensions(:width, :height) = pixels.size;
    String at(int x, int y) {
      final start = (y * width + x) * 4;
      return switch (pixels.rgba.sublist(start, start + 3)) {
        [> 200, < 50, < 50] => 'R',
        [< 50, > 200, < 50] => 'G',
        [< 50, < 50, > 200] => 'B',
        [> 200, > 200, < 50] => 'Y',
        final other => '$other',
      };
    }

    return '${at(4, 4)}${at(width - 5, 4)} '
        '${at(4, height - 5)}${at(width - 5, height - 5)}';
  }

  // Decoding and rendering run outside of the test's time.
  Future<void> _work() async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

void main() {
  for (final scenario in [EditScenario.avatar, EditScenario.avatarCropOnly]) {
    for (final platform in EditPlatform.values) {
      for (final width in [390.0, 1000.0]) {
        testWidgets('${scenario.name}, ${platform.name}, $width: a square '
            'without a change, turned and mirrored', (tester) async {
          final avatar = _Avatar(tester, scenario, platform, width: width);

          final untouched = (await avatar.edit())!;
          expect(untouched.still!.size, const MediaDimensions(60, 60));
          expect(avatar.corners(untouched), 'RG BY');

          final again = (await avatar.edit(saved: untouched))!;
          expect(again.recipe, untouched.recipe);
          expect(avatar.corners(again), 'RG BY');

          final mirrored = (await avatar.edit(taps: ['Mirror']))!;
          expect(avatar.corners(mirrored), 'GR YB');

          final turned = (await avatar.edit(taps: ['Rotate']))!;
          expect(turned.still!.size, const MediaDimensions(60, 60));
          expect(avatar.corners(turned), switch (platform) {
            EditPlatform.macOS || EditPlatform.desktop => 'BR YG',
            _ => 'GY RB',
          });
        });
      }
    }
  }

  testWidgets('a large photo becomes an avatar of 800', (tester) async {
    final avatar = _Avatar(tester, EditScenario.avatar, EditPlatform.iOS);
    final result = (await avatar.edit(scale: 20))!;
    expect(result.still!.size, const MediaDimensions(800, 800));
    expect(avatar.corners(result), 'RG BY');
  });

  testWidgets("a host's own frame: its ratio, its size", (tester) async {
    final banner = EditScenario.avatarCropOnly.copyWith(
      name: 'banner',
      frame: const CropFrame.locked(ratio: 3),
      output: const OutputSpec(maxSide: 300),
    );
    final result = (await _Avatar(
      tester,
      banner,
      EditPlatform.android,
    ).edit(scale: 10))!;
    expect(result.still!.size, const MediaDimensions(300, 100));
  });
}
