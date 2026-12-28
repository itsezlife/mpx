import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_ui/mpx_ui.dart';

import 'viewer_harness.dart';

/// A menu a test host put up: what it was asked to show, and what the
/// viewer and the press did with it.
final class _Shown implements PresentedMenu {
  _Shown(this.menu);

  final ViewerMenu menu;
  final Completer<void> _closed = Completer<void>();
  final List<Offset> tracked = [];
  int closes = 0;
  int releases = 0;
  int cancels = 0;

  bool get isUp => !_closed.isCompleted;

  @override
  Future<void> get closed => _closed.future;

  @override
  void close() {
    closes++;
    if (!_closed.isCompleted) _closed.complete();
  }

  @override
  void track(Offset global) => tracked.add(global);

  @override
  void release() => releases++;

  @override
  void cancel() => cancels++;
}

void main() {
  late List<_Shown> shown;
  late List<String> ran;

  setUp(() {
    shown = [];
    ran = [];
  });

  PresentedMenu present(BuildContext context, ViewerMenu menu) {
    final menuShown = _Shown(menu);
    shown.add(menuShown);
    return menuShown;
  }

  ViewerChrome chrome({bool save = true, bool show = true}) => ViewerChrome(
    presentMenu: present,
    actions: (index, item) => [
      ViewerAction(
        label: 'Share',
        icon: const SizedBox.square(dimension: 24),
        inBar: true,
        onSelected: (_) => ran.add('Share'),
      ),
      if (save)
        ViewerAction(label: 'Save', onSelected: (_) => ran.add('Save $index')),
      if (show)
        ViewerAction(label: 'Show in list', onSelected: (_) => ran.add('Show')),
    ],
  );

  final more = find.byKey(const ValueKey('mpx-viewer-more'));
  final settings = find.byKey(const ValueKey('mpx-viewer-settings'));

  group('the overflow menu', () {
    testWidgets('a tap hands the host the menu actions and the button', (
      tester,
    ) async {
      final harness = ViewerHarness();
      await harness.pump(tester, chrome: chrome());

      await tester.tap(more);
      await tester.pump();

      final menu = shown.single.menu as ViewerMoreMenu;
      expect(menu.actions.map((action) => action.label), [
        'Save',
        'Show in list',
      ]);
      expect(menu.anchor, tester.getRect(more));
      expect(menu.held, isFalse);
      expect(menu.index, 0);
      expect(menu.item.key, photoKey(0));
      // The package's own menu does not open under the host's.
      expect(find.byKey(const ValueKey('mpx-viewer-menu')), findsNothing);

      menu.onSelected(menu.actions.first);
      await tester.pump();
      expect(ran, ['Save 0']);
    });

    testWidgets('a burst of taps never has two menus up', (tester) async {
      final harness = ViewerHarness();
      await harness.pump(tester, chrome: chrome());

      // The button toggles: a tap while the menu is up closes it.
      for (var i = 0; i < 5; i++) {
        await tester.tap(more);
        await tester.pump(const Duration(milliseconds: 20));
        expect(shown.where((menu) => menu.isUp).length, lessThanOrEqualTo(1));
      }
      expect(shown, hasLength(3));
      expect(shown.last.isUp, isTrue);
    });

    testWidgets('a press dragged down out of the button opens it held and '
        'drives it', (tester) async {
      final harness = ViewerHarness();
      await harness.pump(tester, chrome: chrome());
      final button = tester.getRect(more);

      final press = await tester.startGesture(button.center);
      await press.moveBy(const Offset(0, 10));
      await tester.pump();
      expect(shown, isEmpty);

      await press.moveTo(button.bottomCenter + const Offset(0, 20));
      await tester.pump();
      expect(shown.single.menu.held, isTrue);
      expect(shown.single.tracked, isNotEmpty);

      await press.moveTo(button.bottomCenter + const Offset(0, 60));
      await press.up();
      await tester.pump();
      expect(
        shown.single.tracked.last,
        button.bottomCenter + const Offset(0, 60),
      );
      expect(shown.single.releases, 1);
      // The lift is no tap of the button: one menu, still up.
      expect(shown, hasLength(1));
      expect(shown.single.isUp, isTrue);
    });

    testWidgets('closes when the controls hide', (tester) async {
      final harness = ViewerHarness();
      await harness.pump(tester, chrome: chrome());
      await tester.tap(more);
      await tester.pump();

      await tester.tapAt(const Offset(200, 400));
      await tester.pump(const Duration(milliseconds: 301));
      await tester.pump(const Duration(milliseconds: 201));

      expect(harness.state(tester).controlsVisible, isFalse);
      expect(shown.single.closes, 1);
    });

    testWidgets('follows the host\'s actions while it is up, and closes '
        'when none is left', (tester) async {
      final harness = ViewerHarness();
      await harness.pump(tester, chrome: chrome());
      await tester.tap(more);
      await tester.pump();
      final menu = shown.single.menu as ViewerMoreMenu;
      var heard = 0;
      menu.liveActions.addListener(() => heard++);

      // The same rows built anew: nothing to tell.
      await harness.pump(tester, chrome: chrome());
      expect(heard, 0);

      // A right taken away: the open menu loses its row and stays up.
      await harness.pump(tester, chrome: chrome(save: false));
      expect(heard, 1);
      expect(menu.liveActions.value.map((action) => action.label), [
        'Show in list',
      ]);
      expect(shown.single.isUp, isTrue);

      // Nothing left: the menu closes with its button.
      await harness.pump(tester, chrome: chrome(save: false, show: false));
      expect(shown.single.closes, 1);
      expect(more, findsNothing);
    });

    testWidgets('an action that leaves the viewer closes it through its '
        'request, and the group ends reach the host', (tester) async {
      final harness = ViewerHarness();
      await harness.pump(
        tester,
        chrome: ViewerChrome(
          presentMenu: present,
          actions: (index, item) => [
            ViewerAction(
              label: 'Save',
              endsGroup: true,
              onSelected: (_) => ran.add('Save'),
            ),
            ViewerAction(
              label: 'Show in list',
              onSelected: (request) async {
                ran.add('Show');
                await request.closeViewer();
              },
            ),
          ],
        ),
      );
      await tester.tap(more);
      await tester.pump();
      final menu = shown.single.menu as ViewerMoreMenu;
      expect(menu.actions.map((action) => action.endsGroup), [true, false]);

      menu.onSelected(menu.actions.last);
      await tester.pump();
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(ran, ['Show']);
      expect(harness.closed, 1);
    });

    testWidgets('a back closes it alone, the next one the viewer, with no '
        'frame between them either', (tester) async {
      final harness = ViewerHarness();
      await harness.pump(
        tester,
        chrome: chrome(),
        surface: ViewerHarness.onRoute,
      );
      await tester.tap(more);
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(shown.single.closes, 1);
      expect(harness.closed, 0);
      expect(harness.state(tester).isOpen, isTrue);
      expect(harness.state(tester).controlsVisible, isTrue);

      await tester.tap(more);
      await tester.pump();
      expect(shown.last.isUp, isTrue);
      await tester.binding.handlePopRoute();
      await tester.binding.handlePopRoute();
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(shown.last.closes, 1);
      expect(harness.closed, 1);
    });

    testWidgets('closes when the viewer goes', (tester) async {
      final harness = ViewerHarness();
      await harness.pump(tester, chrome: chrome());
      await tester.tap(more);
      await tester.pump();

      await tester.pumpWidget(const SizedBox.shrink());
      expect(shown.single.closes, 1);
    });
  });

  group('the video settings', () {
    late ViewerHarness harness;

    Future<void> open(WidgetTester tester) async {
      harness = ViewerHarness(
        items: ViewerHarness.videos(1),
        videoDuration: const Duration(seconds: 60),
      );
      await harness.pump(tester, chrome: chrome());
      await tester.tap(settings);
      await tester.pump();
    }

    testWidgets('a tap hands the host the speed and its rule', (tester) async {
      await open(tester);

      final menu = shown.single.menu as ViewerSettingsMenu;
      expect(menu.anchor, tester.getRect(settings));
      expect(menu.settings.speed.value, 1);
      expect(
        menu.settings.speedRule.presets,
        ViewerPolicy.$Android.video.speed.presets,
      );
      expect(menu.settings.qualities, isEmpty);
      expect(menu.strings.speed, 'Speed');
      // The package's own panel does not open.
      expect(
        find.byKey(const ValueKey('mpx-viewer-settings-panel')),
        findsNothing,
      );

      var heard = 0;
      void listener() => heard++;
      menu.settings.speed.addListener(listener);
      menu.settings.onSpeed(1.5);
      await tester.pump();
      menu.settings.speed.removeListener(listener);

      expect(menu.settings.speed.value, 1.5);
      expect(harness.lease(tester).state.value.speed, 1.5);
      expect(heard, greaterThan(0));
    });

    testWidgets('the controls stay while the menu is up, and hide after it', (
      tester,
    ) async {
      await open(tester);

      await tester.pump(const Duration(seconds: 10));
      expect(harness.state(tester).controlsVisible, isTrue);
      expect(shown.single.isUp, isTrue);

      shown.single.close();
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(harness.state(tester).controlsVisible, isFalse);
    });

    testWidgets('hands over the loop: the policy\'s rule until the user '
        'sets it, then the user\'s, whatever the rule', (tester) async {
      // A minute long: the policy does not loop it.
      await open(tester);
      final menu = shown.single.menu as ViewerSettingsMenu;
      final looping = menu.settings.looping!;
      expect(looping.value, isFalse);
      expect(harness.lease(tester).state.value.looping, isFalse);

      var heard = 0;
      void listener() => heard++;
      looping.addListener(listener);
      menu.settings.onLooping!(true);
      await tester.pump();
      expect(looping.value, isTrue);
      expect(harness.lease(tester).state.value.looping, isTrue);
      expect(heard, 1);

      // The player's own state changes (a seek, the speed) keep the choice.
      menu.settings.onSpeed(2);
      await tester.pump();
      expect(harness.lease(tester).state.value.looping, isTrue);

      menu.settings.onLooping!(false);
      await tester.pump();
      looping.removeListener(listener);
      expect(looping.value, isFalse);
      expect(harness.lease(tester).state.value.looping, isFalse);
    });

    testWidgets('a short video loops by the rule until the user stops it', (
      tester,
    ) async {
      harness = ViewerHarness(
        items: ViewerHarness.videos(1),
        videoDuration: const Duration(seconds: 10),
      );
      await harness.pump(tester, chrome: chrome());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(settings);
      await tester.pump();
      final menu = shown.single.menu as ViewerSettingsMenu;
      expect(menu.settings.looping!.value, isTrue);

      menu.settings.onLooping!(false);
      await tester.pump(const Duration(milliseconds: 50));
      expect(menu.settings.looping!.value, isFalse);
      expect(harness.lease(tester).state.value.looping, isFalse);
    });

    testWidgets('hands over the qualities when there is a choice', (
      tester,
    ) async {
      harness = ViewerHarness(
        items: ViewerHarness.videos(1),
        videoDuration: const Duration(seconds: 60),
      );
      final qualities = [
        ViewerQuality(label: '720p', key: videoKey(0)),
        ViewerQuality(label: '360p', key: videoKey(7)),
      ];
      await harness.pump(
        tester,
        chrome: chrome(),
        qualitiesOf: (index, item) => qualities,
      );
      await tester.tap(settings);
      await tester.pump();

      final menu = shown.single.menu as ViewerSettingsMenu;
      expect(menu.settings.qualities, qualities);
      expect(menu.settings.onQuality, isNotNull);
    });
  });
}
