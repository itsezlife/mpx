import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';

import 'library_picker_test.dart' show PickerHarness, cell;

const _android = LibraryGridPolicy.$Android;
const _ios = LibraryGridPolicy.$IOS;

Finder _key(String key) => find.byKey(ValueKey(key));

String _name(LibraryGridPolicy policy) =>
    identical(policy, _ios) ? r'$IOS' : r'$Android';

void main() {
  group('the picker\'s own states', () {
    // What each state shows, and the rig that gets there.
    final states =
        <
          (
            String,
            PickerHarness Function(),
            Finder Function(LibraryGridPolicy),
            bool,
          )
        >[
          (
            'not determined',
            () => PickerHarness(
              access: LibraryAccess.notDetermined,
              grantOnRequest: LibraryAccess.notDetermined,
            ),
            (_) => _key('mpx-picker-loading'),
            true,
          ),
          (
            'loading',
            () =>
                PickerHarness()..library.albumsHeld = Completer<void>().future,
            (_) => _key('mpx-picker-loading'),
            true,
          ),
          (
            'failed',
            () => PickerHarness()..library.albumsError = Exception('no'),
            (_) => _key('mpx-failed-retry'),
            true,
          ),
          (
            'denied',
            () => PickerHarness(access: LibraryAccess.denied),
            (policy) => _key(
              identical(policy, _ios)
                  ? 'mpx-denied-settings'
                  : 'mpx-denied-access',
            ),
            true,
          ),
          (
            'restricted',
            () => PickerHarness(access: LibraryAccess.restricted),
            (_) => find.text('Access is restricted'),
            true,
          ),
          (
            'not allowed',
            PickerHarness.new,
            (_) => find.text('Media is not allowed here'),
            false,
          ),
          (
            'empty',
            () => PickerHarness(assets: 0),
            (_) => find.text('No photos yet'),
            true,
          ),
        ];

    for (final policy in [_android, _ios]) {
      for (final (name, rig, content, allowed) in states) {
        testWidgets('$name scrolls on the host\'s controller, its content '
            'clear of the chrome (${_name(policy)})', (tester) async {
          final h = rig();
          final controller = ScrollController();
          addTearDown(controller.dispose);
          h.media.value = const MediaQueryData(
            size: Size(390, 800),
            padding: EdgeInsets.only(bottom: 300),
          );
          await h.pump(
            tester,
            policy: policy,
            mediaAllowed: allowed,
            controller: controller,
            chromeOverGrid: const EdgeInsets.only(top: 56),
          );
          if (name == 'failed') tester.takeException();
          expect(controller.hasClients, isTrue);
          expect(
            controller.position.physics.shouldAcceptUserOffset(
              controller.position,
            ),
            isTrue,
            reason: 'a sheet under it follows a drag',
          );
          final rect = tester.getRect(content(policy));
          expect(rect.bottom, lessThanOrEqualTo(500));
          expect(rect.top, greaterThanOrEqualTo(56));
        });
      }
    }
  });

  group('reading the albums', () {
    testWidgets('a failed read says so and is read again on a tap; a burst '
        'reads once', (tester) async {
      final h = PickerHarness();
      h.library.albumsError = Exception('no');
      await h.pump(tester);
      expect(tester.takeException(), isException);
      expect(find.text('Could not read the photos'), findsOneWidget);
      expect(_key('mpx-picker-loading'), findsNothing);

      final calls = h.library.albumsCalls;
      h.library.albumsError = null;
      await tester.tap(_key('mpx-failed-retry'));
      await tester.tap(_key('mpx-failed-retry'));
      await PickerHarness.settle(tester);
      expect(h.library.albumsCalls, calls + 1);
      expect(cell(0), findsOneWidget);
    });

    testWidgets('a failed read again keeps the albums shown', (tester) async {
      final h = PickerHarness();
      final picker = GlobalKey<LibraryPickerState>();
      await h.pump(tester, pickerKey: picker);
      h.library.albumsError = Exception('no');
      await picker.currentState!.reload();
      await PickerHarness.settle(tester);
      expect(tester.takeException(), isException);
      expect(cell(0), findsOneWidget);
    });

    testWidgets('the host draws the wait and the failure', (tester) async {
      final read = Completer<void>();
      final seen = <LibraryPickerStatus>[];
      final h = PickerHarness();
      h.library
        ..albumsHeld = read.future
        ..albumsError = Exception('no');
      await h.pump(
        tester,
        statusBuilder: (_, status) {
          seen.add(status);
          return const SizedBox.expand();
        },
      );
      expect(seen.last, isA<LibraryPickerLoading>());
      read.complete();
      await PickerHarness.settle(tester);
      expect(tester.takeException(), isException);
      final failed = seen.last as LibraryPickerFailed;
      h.library.albumsError = null;
      await failed.retry();
      await PickerHarness.settle(tester);
      expect(cell(0), findsOneWidget);
    });
  });

  group('banners', () {
    for (final (name, access, policy, camera, key) in [
      ('limited', LibraryAccess.limited, _ios, false, 'mpx-limited-banner'),
      ('partial', LibraryAccess.partial, _android, false, 'mpx-partial-banner'),
      (
        'camera denied',
        LibraryAccess.full,
        _ios,
        true,
        'mpx-camera-denied-banner',
      ),
    ]) {
      testWidgets('$name scrolls away with the grid', (tester) async {
        final h = PickerHarness(assets: 300, access: access);
        await h.pump(tester, policy: policy, cameraDenied: camera);
        final banner = tester.getRect(_key(key));
        expect(
          tester.getRect(cell(0)).top,
          greaterThanOrEqualTo(banner.bottom),
        );
        await tester.drag(find.byType(LibraryGrid), const Offset(0, -200));
        await PickerHarness.settle(tester);
        expect(_key(key).hitTestable(), findsNothing);
      });

      testWidgets('$name: a burst of taps asks once', (tester) async {
        final h = PickerHarness(access: access);
        await h.pump(tester, policy: policy, cameraDenied: camera);
        for (var i = 0; i < 4; i++) {
          await tester.tap(_key(key), warnIfMissed: false);
          await tester.pump(const Duration(milliseconds: 20));
        }
        await PickerHarness.settle(tester);
        switch (access) {
          case LibraryAccess.limited:
            expect(_key('mpx-manage-0'), findsOneWidget);
            await tester.tap(_key('mpx-manage-1'));
            await tester.tap(_key('mpx-manage-1'), warnIfMissed: false);
            await PickerHarness.settle(tester);
            expect(h.library.openSettingsCalls, 1);
            expect(cell(0), findsOneWidget, reason: 'one route popped');
          case LibraryAccess.partial:
            expect(h.library.manageSelectedCalls, 1);
          case _:
            expect(h.library.openSettingsCalls, 1);
        }
      });
    }

    testWidgets('the host draws a banner and acts on it', (tester) async {
      final h = PickerHarness(access: LibraryAccess.limited);
      LibraryPickerBanner? given;
      await h.pump(
        tester,
        policy: _ios,
        bannerBuilder: (_, banner) {
          given = banner;
          return const SizedBox(key: ValueKey('host-banner'), height: 70);
        },
      );
      expect(_key('mpx-limited-banner'), findsNothing);
      expect(tester.getSize(_key('host-banner')), const Size(390, 70));
      final banner = given! as LibraryPickerBanner$Limited;
      await banner.selectMore();
      expect(h.library.manageSelectedCalls, 1);
      await banner.openSettings();
      expect(h.library.openSettingsCalls, 0, reason: 'one request of a burst');
    });

    testWidgets('an empty album keeps its banner', (tester) async {
      final h = PickerHarness(assets: 0, access: LibraryAccess.partial);
      await h.pump(tester);
      expect(_key('mpx-partial-banner'), findsOneWidget);
    });

    testWidgets('an empty album hands its banner to a host that draws it', (
      tester,
    ) async {
      final h = PickerHarness(assets: 0, access: LibraryAccess.partial);
      await h.pump(
        tester,
        statusBuilder: (_, status) => switch (status) {
          LibraryPickerEmpty(:final banners?) => KeyedSubtree(
            key: const ValueKey('placed'),
            child: Align(alignment: Alignment.bottomCenter, child: banners),
          ),
          _ => null,
        },
      );
      expect(
        find.descendant(
          of: _key('placed'),
          matching: _key('mpx-partial-banner'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a swipe over the grid takes the cells under the finger, and '
        'the lookup answers by the scroll offset, banner and all', (
      tester,
    ) async {
      final h = PickerHarness(assets: 300, access: LibraryAccess.partial);
      final lookup = LibraryGridLookup();
      addTearDown(lookup.dispose);
      await h.pump(
        tester,
        lookup: lookup,
        bannerBuilder: (_, _) => const SizedBox(height: 260),
      );
      // Rows of 128.67 and a gap of 2 under 260 of banner.
      expect(lookup.assetAt(259)?.id, FakeMediaLibrary.assetAt(0).id);
      expect(lookup.assetAt(262 + 131)?.id, FakeMediaLibrary.assetAt(3).id);

      final gesture = await tester.startGesture(tester.getCenter(cell(0)));
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(tester.getCenter(cell(2)));
      await tester.pump();
      await gesture.up();
      await PickerHarness.settle(tester);
      expect(h.selection.keys, hasLength(3));
      expect(h.selection.keys, [
        for (var i = 0; i < 3; i++)
          LibraryKeys.libraryKeyOf(FakeMediaLibrary.assetAt(i)),
      ]);
    });
  });

  group('press feedback', () {
    // A host's ink: a marked box around what it is given.
    Widget ink(BuildContext context, MpxPress press) => GestureDetector(
      key: const ValueKey('ink'),
      onTap: press.onTap,
      child: press.child,
    );
    Finder inkIn(Finder scope) =>
        find.descendant(of: scope, matching: _key('ink'));

    for (final (policy, checks) in [(_android, 0), (_ios, 1)]) {
      testWidgets('${_name(policy)}: the switcher has it, a picture and the '
          'camera slot have none, a check $checks', (tester) async {
        final h = PickerHarness();
        await h.pump(tester, policy: policy, press: ink, cameraSlot: true);
        expect(inkIn(_key('mpx-album-switcher')), findsOneWidget);
        expect(inkIn(cell(0)), findsNWidgets(checks));
        if (checks == 1) {
          expect(
            tester.getSize(inkIn(cell(0))),
            Size.square(policy.checkHitSize),
          );
        }
        expect(
          find.ancestor(of: _key('camera'), matching: _key('ink')),
          findsNothing,
        );
      });
    }

    testWidgets('the states\' buttons and the banners have it', (tester) async {
      final denied = PickerHarness(access: LibraryAccess.denied);
      await denied.pump(tester, press: ink);
      await tester.tap(inkIn(_key('mpx-denied-camera')));
      expect(denied.cameras, 1);
      expect(inkIn(_key('mpx-denied-access')), findsOneWidget);
    });

    testWidgets('without a host\'s the stock highlight shows the press', (
      tester,
    ) async {
      final h = PickerHarness(access: LibraryAccess.partial);
      await h.pump(tester);
      final highlight = find.descendant(
        of: _key('mpx-partial-banner'),
        matching: _key('mpx-press'),
      );
      FadeTransition fade() => tester.widget<FadeTransition>(highlight);
      expect(fade().opacity.value, 0);
      final gesture = await tester.startGesture(
        tester.getCenter(_key('mpx-partial-banner')),
      );
      await tester.pump(const Duration(milliseconds: 150));
      expect(fade().opacity.value, 1);
      await gesture.up();
      await PickerHarness.settle(tester);
    });
  });

  group('guards', () {
    testWidgets('a burst on the camera slot opens one camera', (tester) async {
      final h = PickerHarness();
      await h.pump(tester, cameraSlot: true);
      for (var i = 0; i < 4; i++) {
        await tester.tap(_key('camera'));
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(h.cameraTaps, 1);
      await tester.pump(RequestGuard.defaultWindow);
      await tester.tap(_key('camera'));
      expect(h.cameraTaps, 2);
    });

    testWidgets('a burst on the denied state asks and opens the camera once', (
      tester,
    ) async {
      final h = PickerHarness(access: LibraryAccess.denied);
      await h.pump(tester);
      for (var i = 0; i < 4; i++) {
        await tester.tap(_key('mpx-denied-access'));
        await tester.tap(_key('mpx-denied-camera'));
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(h.library.requestAccessCalls, 1);
      expect(h.library.openSettingsCalls, 1);
      expect(h.cameras, 1);
    });

    testWidgets('a double tap on the album list closes the list alone', (
      tester,
    ) async {
      final h = PickerHarness();
      await h.pump(tester);
      await tester.tap(_key('mpx-album-switcher'));
      await PickerHarness.settle(tester);
      await tester.tap(_key('mpx-album-all'));
      await tester.tap(_key('mpx-album-all'), warnIfMissed: false);
      await PickerHarness.settle(tester);
      expect(cell(0), findsOneWidget);
    });
  });

  // Every token its own colour that is no default: what the picker paints
  // with a colour outside of them came from somewhere else.
  group('the host\'s colours', () {
    const ink = Color(0xFF101112);
    const light = LibraryGridTokens(
      background: Color(0xFFFFFFFF),
      cellPlaceholder: Color(0xFFE5E5EA),
      checkFill: Color(0xFF0A7AFE),
      checkRing: Color(0xFFFAFAFA),
      checkIdleFill: Color(0x22112233),
      checkNumber: TextStyle(color: Color(0xFFFDFDFD), fontSize: 13),
      badgeForeground: Color(0xFFFCFCFC),
      badgeFill: Color(0x55334455),
      shade: Color(0x88112233),
      cameraSlotBackground: Color(0xFFD1D1D6),
      text: TextStyle(color: ink, fontSize: 15),
      title: TextStyle(color: ink, fontSize: 17),
      secondaryText: TextStyle(color: Color(0xFF6D6D72), fontSize: 13),
      accent: Color(0xFF0A7AFF),
      bannerFill: Color(0xFFF2F2F7),
      menuFill: Color(0xFFF9F9F9),
      pressed: Color(0x1F000000),
      buttonText: TextStyle(color: Color(0xFFFEFEFE), fontSize: 15),
    );
    final hosts = {
      for (final color in [
        light.background,
        light.cellPlaceholder,
        light.checkFill,
        light.checkRing,
        light.checkIdleFill,
        light.checkNumber.color!,
        light.badgeForeground,
        light.badgeFill,
        light.shade,
        light.shade.withValues(alpha: 0),
        light.cameraSlotBackground,
        ink,
        light.secondaryText.color!,
        light.accent,
        light.bannerFill,
        light.menuFill,
        light.pressed,
        light.buttonText!.color!,
      ])
        color,
    };

    // The dimming under an open list, of no theme.
    const barrier = Color(0x33000000);

    Iterable<Color> painted(WidgetTester tester) sync* {
      for (final widget in tester.allWidgets) {
        switch (widget) {
          case ColoredBox(:final color):
            yield color;
          case DecoratedBox(
            decoration: BoxDecoration(
              :final color,
              :final border,
              :final gradient,
            ),
          ):
            if (color case final color?) yield color;
            if (border case Border(:final top)) yield top.color;
            yield* gradient?.colors ?? const [];
          case RichText(:final text):
            if (text.style?.color case final color?) yield color;
          case _:
            break;
        }
      }
    }

    for (final policy in [_android, _ios]) {
      for (final access in LibraryAccess.values) {
        testWidgets('${access.name} paints with them alone '
            '(${_name(policy)})', (tester) async {
          final h = PickerHarness(access: access);
          await h.pump(
            tester,
            policy: policy,
            tokens: light,
            cameraDenied: true,
          );
          if (access.canRead) {
            h.selection.toggle(
              LibraryKeys.libraryKeyOf(FakeMediaLibrary.assetAt(0)),
            );
            await PickerHarness.settle(tester);
            await tester.tap(_key('mpx-album-switcher'));
            await PickerHarness.settle(tester);
          }
          expect(
            painted(tester).where(
              (color) =>
                  !hosts.contains(color) && color != barrier && color.a > 0,
            ),
            isEmpty,
          );
        });
      }
    }
  });

  testWidgets('with a top inset the first row starts under it, and the rows '
      'scroll through it', (tester) async {
    final harness = PickerHarness();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await harness.pump(tester, controller: controller);
    final flush = tester.getRect(cell(0)).top;
    await tester.pumpWidget(const SizedBox());
    final inset = PickerHarness();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await inset.pump(tester, controller: scroll, topInset: 68);
    expect(tester.getRect(cell(0)).top, flush + 68);
    scroll.jumpTo(68);
    await tester.pump();
    expect(tester.getRect(cell(0)).top, flush);
  });
}
