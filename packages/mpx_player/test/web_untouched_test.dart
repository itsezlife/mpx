/// A page nobody touched, in a browser that refuses it a sound: `flutter test
/// --platform chrome test/web_untouched_test.dart`, without `tool/chrome.sh`,
/// which lifts that rule.
@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

import 'web/page_media.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('a play is refused as a state, and the engine is whole', () async {
    final tone = PageMedia.urlOf(PageMedia.tone());
    final backend = WebPlayerBackend.inBrowser(
      sourcesOf: (_) => [PageMedia.source(tone, 'audio/wav')],
    )!;
    addTearDown(backend.dispose);
    final engine = backend.create(
      const MediaKey.remote('tone'),
      use: PlayerEngineUse.sound,
    );
    engine
      ..prepare()
      ..play();
    for (var i = 0; i < 100 && !engine.state.value.isRefused; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect(engine.state.value.isRefused, isTrue);
    expect(engine.state.value.playing, isFalse);
    expect(engine.state.value.phase, isNot(PlayerPhase.failed));
    expect(engine.position, Duration.zero);
  });
}
