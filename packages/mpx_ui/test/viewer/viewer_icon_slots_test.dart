import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';

import 'viewer_harness.dart';

// A host's icon: records the icon theme it is placed in.
class _Icon extends StatelessWidget {
  const _Icon(this.name, this.themes);

  final String name;
  final Map<String, IconThemeData> themes;

  @override
  Widget build(BuildContext context) {
    themes[name] = IconTheme.of(context);
    return SizedBox.square(key: ValueKey(name), dimension: 8);
  }
}

const _play = ValueKey('mpx-viewer-play');
const _settings = ValueKey('mpx-viewer-settings');
const _foreground = ViewerTokens();

Finder _inside(Key button, Key icon) =>
    find.descendant(of: find.byKey(button), matching: find.byKey(icon));

// The painter of the default glyph inside [button], by its type's name.
String? _glyphOf(WidgetTester tester, Key button) {
  final paints = find.descendant(
    of: find.byKey(button),
    matching: find.byType(CustomPaint),
  );
  if (paints.evaluate().isEmpty) return null;
  return tester
      .widget<CustomPaint>(paints.first)
      .painter
      .runtimeType
      .toString();
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  group('the play button', () {
    testWidgets('shows the host\'s pause icon while playing and its play '
        'icon while paused, each in the glyph\'s size and colour', (
      tester,
    ) async {
      final themes = <String, IconThemeData>{};
      final harness = ViewerHarness(
        items: ViewerHarness.videos(1),
        videoDuration: const Duration(seconds: 60),
      );
      await harness.pump(
        tester,
        chrome: ViewerChrome(
          playIcon: _Icon('play', themes),
          pauseIcon: _Icon('pause', themes),
        ),
      );
      await _settle(tester);
      expect(harness.lease(tester).state.value.playing, isTrue);
      expect(_inside(_play, const ValueKey('pause')), findsOneWidget);
      expect(_inside(_play, const ValueKey('play')), findsNothing);
      expect(_glyphOf(tester, _play), isNull);

      harness.lease(tester).pause();
      await tester.pump();
      expect(_inside(_play, const ValueKey('play')), findsOneWidget);
      expect(_inside(_play, const ValueKey('pause')), findsNothing);

      for (final name in ['play', 'pause']) {
        expect(themes[name]!.size, ViewerVideoControls.glyphSize);
        expect(themes[name]!.color, _foreground.foreground);
      }
    });

    testWidgets('without host icons draws its own glyph', (tester) async {
      final harness = ViewerHarness(
        items: ViewerHarness.videos(1),
        videoDuration: const Duration(seconds: 60),
      );
      await harness.pump(tester, chrome: const ViewerChrome());
      await _settle(tester);

      expect(_glyphOf(tester, _play), '_PlayGlyph');
      harness.lease(tester).pause();
      await tester.pump();
      expect(_glyphOf(tester, _play), '_PlayGlyph');
    });
  });

  group('the settings button of the controls', () {
    Future<void> pumpPage(WidgetTester tester, {Widget? settingsIcon}) async {
      final backend = FakePlayerBackend(duration: const Duration(minutes: 1));
      final pool = PlayerPool(backend: backend);
      addTearDown(pool.dispose);
      tester.view.physicalSize = viewerSize;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ViewerVideoPage(
            item: ViewerHarness.videos(1).single,
            players: pool,
            settingsIcon: settingsIcon,
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('shows the host\'s icon in the glyph\'s size and colour', (
      tester,
    ) async {
      final themes = <String, IconThemeData>{};
      await pumpPage(tester, settingsIcon: _Icon('settings', themes));

      expect(_inside(_settings, const ValueKey('settings')), findsOneWidget);
      expect(_glyphOf(tester, _settings), isNull);
      expect(themes['settings']!.size, ViewerVideoControls.settingsGlyphSize);
      expect(themes['settings']!.color, _foreground.foreground);
    });

    testWidgets('without a host icon draws its own sliders', (tester) async {
      await pumpPage(tester);

      expect(_glyphOf(tester, _settings), '_SettingsGlyph');
    });
  });

  group('the top bar\'s default glyphs', () {
    testWidgets('the back arrow is one path, drawn once', (tester) async {
      final harness = ViewerHarness(
        items: ViewerHarness.videos(1),
        videoDuration: const Duration(seconds: 60),
      );
      await harness.pump(tester, chrome: const ViewerChrome());
      await _settle(tester);

      final glyph = tester.renderObject<RenderCustomPaint>(
        find.descendant(
          of: find.byKey(const ValueKey('mpx-viewer-back')),
          matching: find.byType(CustomPaint),
        ),
      );
      expect(glyph, paintsExactlyCountTimes(#drawPath, 1));
      expect(glyph, paintsExactlyCountTimes(#drawLine, 0));
    });
  });
}
