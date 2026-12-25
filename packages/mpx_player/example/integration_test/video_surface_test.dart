import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player_example/local_media.dart';
import 'package:mpx_ui/mpx_ui.dart';

import 'grey_frame.dart';

/// The VideoSurface contract on the platform's own player, and the paused
/// picture beside the frame read for the same time.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late LocalMedia media;

  setUpAll(() async => media = await LocalMedia.start());
  tearDownAll(() => media.close());

  PlayerPool poolOf() {
    final pool = PlayerPool(backend: media.backend);
    addTearDown(pool.dispose);
    return pool;
  }

  for (final (name, key, size) in [
    ('clip with sound', LocalMedia.clip, const MediaDimensions(256, 144)),
    ('turned clip', LocalMedia.turned, const MediaDimensions(108, 192)),
  ]) {
    group(name, () {
      VideoSurfaceContract.run(() {
        final pool = poolOf();
        final surface = PlayerVideoSurface(pool: pool, key: key);
        return VideoSurfaceHarness(
          surface: surface,
          size: size,
          settle: () => Future<void>.delayed(const Duration(milliseconds: 50)),
          release: surface.release,
          unplayable: PlayerVideoSurface(pool: pool, key: LocalMedia.garbage),
          tolerance: const Duration(milliseconds: 80),
        );
      });
    });
  }

  // The turned clip is in BT.709; the other names no space and is taken for
  // BT.601 by its size.
  for (final (name, key, size) in [
    ('clip with sound', LocalMedia.clip, const Size(256, 144)),
    ('turned clip', LocalMedia.turned, const Size(108, 192)),
  ]) {
    testWidgets('paused, the picture and the frame read at its time are the '
        'same: $name', (tester) async {
      final surface = PlayerVideoSurface(pool: poolOf(), key: key);
      addTearDown(surface.release);
      final boundary = GlobalKey();
      await tester.pumpWidget(
        Center(
          child: RepaintBoundary(
            key: boundary,
            child: SizedBox.fromSize(
              size: size,
              child: Builder(builder: surface.buildPicture),
            ),
          ),
        ),
      );

      Future<GreyFrame> shown() async {
        final object =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await object.toImage();
        final grey = await GreyFrame.of(image);
        image.dispose();
        return grey;
      }

      Future<void> wait() async {
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      await wait();
      for (final milliseconds in [1010, 2500, 4279]) {
        final position = Duration(milliseconds: milliseconds);
        surface.seekTo(position);
        await wait();
        final frame = await surface.frames.frameAt(position);
        final read = await GreyFrame.of(frame!.image);
        frame.dispose();
        final picture = await shown();
        for (final (x, y) in [(0.1, 0.1), (0.5, 0.6), (0.9, 0.9)]) {
          final (a, b) = (picture.at(x, y), read.at(x, y));
          for (var channel = 0; channel < 3; channel++) {
            expect(
              a[channel],
              closeTo(b[channel], 3),
              reason: '$a and $b at $milliseconds ms, ($x, $y)',
            );
          }
        }
      }
    });
  }
}
