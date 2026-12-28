@TestOn('browser')
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

void main() {
  const round = MediaKey.remote('round');

  testWidgets('a view shows the frames of a round video, and its stand-in '
      'once another has the element', (tester) async {
    final backend = WebPlayerBackend.inBrowser(
      sourcesOf: (key) => [
        PlayerSource(
          RangedRequest(
            url: Uri.base.resolve('/files/round.mp4'),
            cacheKey: const BytesCacheKey('round'),
          ),
        ),
      ],
    )!;
    addTearDown(backend.dispose);
    final engine = backend.create(round)..prepare();

    Future<void> until(String what, bool Function() done) async {
      for (var i = 0; i < 200; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
        if (done()) return;
      }
      fail('never: $what; ${engine.state.value}');
    }

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox.square(
            dimension: 64,
            child: PlayerPicture(
              state: engine.state,
              standIn: const Text('stand-in'),
            ),
          ),
        ),
      ),
    );
    expect(find.text('stand-in'), findsOneWidget);

    RawImage? shown() => tester
        .widgetList<RawImage>(find.byType(RawImage))
        .where((widget) => widget.image != null)
        .firstOrNull;
    // Paused, it shows the frame it stands on.
    await until('a frame', () => shown() != null);
    final first = shown()!.image!;
    expect((first.width, first.height), (64, 64));
    final pixels = await tester.runAsync(first.toByteData);
    expect(pixels!.getUint8(0), greaterThan(200));
    expect(pixels.getUint8(1), lessThan(60));

    engine.play();
    await until('the next frame', () => !identical(shown()?.image, first));

    backend.create(round)
      ..prepare()
      ..play();
    await until(
      'the stand-in',
      () => find.text('stand-in').evaluate().isNotEmpty,
    );
  });
}
