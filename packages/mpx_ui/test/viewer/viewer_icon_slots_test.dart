import 'dart:async';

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

// A presented menu that is never drawn.
final class _NoMenu implements PresentedMenu {
  @override
  Future<void> get closed => Completer<void>().future;

  @override
  void close() {}

  @override
  void track(Offset global) {}

  @override
  void release() {}

  @override
  void cancel() {}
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

    testWidgets('a host\'s one icon for both states is built with the play '
        'state and kept across it, over the two icons', (tester) async {
      final built = <bool>[];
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
          playPauseIcon: (context, {required playing}) {
            built.add(playing);
            return _Icon('both', themes);
          },
        ),
      );
      await _settle(tester);
      expect(built.last, isTrue);
      expect(_inside(_play, const ValueKey('both')), findsOneWidget);
      expect(_inside(_play, const ValueKey('pause')), findsNothing);
      final element = tester.element(_inside(_play, const ValueKey('both')));

      harness.lease(tester).pause();
      await tester.pump();
      expect(built.last, isFalse);
      expect(_inside(_play, const ValueKey('play')), findsNothing);
      // The same element: a stateful icon animates the change.
      expect(tester.element(_inside(_play, const ValueKey('both'))), element);
      expect(themes['both']!.size, ViewerVideoControls.glyphSize);
      expect(themes['both']!.color, _foreground.foreground);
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

  group('the top bar\'s settings button', () {
    testWidgets('a host\'s icon per speed is built at the speed playing and '
        'again as it changes', (tester) async {
      final speeds = <double>[];
      ViewerVideoSettings? settings;
      final harness = ViewerHarness(
        items: ViewerHarness.videos(1),
        videoDuration: const Duration(seconds: 60),
      );
      await harness.pump(
        tester,
        chrome: ViewerChrome(
          settingsIcon: const SizedBox.square(
            key: ValueKey('fixed'),
            dimension: 8,
          ),
          settingsIconOf: (context, speed) {
            speeds.add(speed);
            return SizedBox.square(key: ValueKey('at $speed'), dimension: 8);
          },
          presentMenu: (context, menu) {
            if (menu case ViewerSettingsMenu(settings: final s)) settings = s;
            return _NoMenu();
          },
        ),
      );
      await _settle(tester);
      expect(_inside(_settings, const ValueKey('at 1.0')), findsOneWidget);
      expect(_inside(_settings, const ValueKey('fixed')), findsNothing);

      await tester.tap(find.byKey(_settings));
      await tester.pump();
      settings!.onSpeed(1.5);
      await tester.pump();
      expect(speeds.last, 1.5);
      expect(_inside(_settings, const ValueKey('at 1.5')), findsOneWidget);
    });
  });

  group('the top bar\'s buttons', () {
    testWidgets('a host\'s builder makes every one of them, around its icon, '
        'and a tap on what it built reaches the button', (tester) async {
      final built = <String, ViewerBarButton>{};
      final presented = <ViewerMenu>[];
      final shared = <int>[];
      final harness = ViewerHarness(
        items: ViewerHarness.videos(1),
        videoDuration: const Duration(seconds: 60),
      );
      await harness.pump(
        tester,
        chrome: ViewerChrome(
          actions: (index, item) => [
            ViewerAction(
              label: 'Share',
              icon: const SizedBox.square(dimension: 8),
              inBar: true,
              onSelected: (request) => shared.add(request.index),
            ),
            ViewerAction(label: 'Save', onSelected: (_) {}),
          ],
          presentMenu: (context, menu) {
            presented.add(menu);
            return _NoMenu();
          },
          barButton: (context, button) {
            built[button.label] = button;
            return GestureDetector(
              key: ValueKey('host ${button.label}'),
              behavior: HitTestBehavior.opaque,
              onTap: button.onTap,
              child: SizedBox.square(
                dimension: button.extent,
                child: button.child,
              ),
            );
          },
        ),
      );
      await _settle(tester);

      expect(
        built.keys,
        containsAll(<String>['Back', 'Share', 'Settings', 'More']),
      );
      expect(built.values.map((b) => b.extent).toSet(), {
        ViewerPolicy.$Android.chrome.topBarHeight,
      });
      // The icon comes in the glyph's size and colour.
      final icon = find.descendant(
        of: find.byKey(const ValueKey('host More')),
        matching: find.byType(IconTheme),
      );
      expect(tester.widget<IconTheme>(icon.first).data.size, 24);
      expect(
        tester.widget<IconTheme>(icon.first).data.color,
        _foreground.foreground,
      );

      await tester.tap(find.byKey(const ValueKey('host Share')));
      await tester.pump();
      expect(shared, [0]);

      await tester.tap(find.byKey(const ValueKey('host More')));
      await tester.pump();
      expect(presented.single, isA<ViewerMoreMenu>());
    });

    testWidgets('without one, the plain button takes taps', (tester) async {
      final harness = ViewerHarness(count: 2);
      await harness.pump(tester, chrome: const ViewerChrome());
      await _settle(tester);

      await tester.tap(find.byKey(const ValueKey('mpx-viewer-back')));
      await _settle(tester);
      expect(harness.closed, 1);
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
