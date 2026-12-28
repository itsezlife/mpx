import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';

void main() {
  const android = LibraryGridPolicy.$Android;
  const ios = LibraryGridPolicy.$IOS;

  test('the step an ask takes, by access and platform', () {
    const prompt = LibraryAccessStep.prompt;
    const settings = LibraryAccessStep.settings;
    const none = LibraryAccessStep.none;
    const table = <(LibraryAccess, LibraryAccessStep, LibraryAccessStep)>[
      (LibraryAccess.notDetermined, prompt, prompt),
      (LibraryAccess.denied, prompt, settings),
      (LibraryAccess.restricted, none, settings),
      (LibraryAccess.limited, none, none),
      (LibraryAccess.partial, none, none),
      (LibraryAccess.full, none, none),
    ];
    expect([for (final (access, _, _) in table) access], LibraryAccess.values);
    for (final (access, onAndroid, onIos) in table) {
      expect(android.accessStep(access), onAndroid, reason: '$access');
      expect(ios.accessStep(access), onIos, reason: '$access');
    }
  });

  test('the step after a prompt: the settings only for a denial that showed '
      'none', () {
    for (final access in LibraryAccess.values) {
      expect(
        android.accessStepAfterPrompt(access, prompted: true),
        LibraryAccessStep.none,
        reason: '$access, answered',
      );
      expect(
        android.accessStepAfterPrompt(access, prompted: false),
        access == LibraryAccess.denied
            ? LibraryAccessStep.settings
            : LibraryAccessStep.none,
        reason: '$access, silent',
      );
    }
  });

  group('session', () {
    LibraryAccessSession sessionOf(
      FakeMediaLibrary library, {
      LibraryGridPolicy policy = android,
    }) {
      addTearDown(library.dispose);
      final session = LibraryAccessSession(library, policy: policy);
      addTearDown(session.dispose);
      return session;
    }

    testWidgets('begin asks once, and only for an access never asked for', (
      tester,
    ) async {
      final asked = FakeMediaLibrary(
        access: LibraryAccess.notDetermined,
        grantOnRequest: LibraryAccess.notDetermined,
      );
      final session = sessionOf(asked);
      await session.begin();
      await session.begin();
      expect(asked.requestAccessCalls, 1);

      final denied = FakeMediaLibrary(access: LibraryAccess.denied);
      await sessionOf(denied).begin();
      expect(denied.requestAccessCalls, 0);
    });

    testWidgets(r'$Android: a denial that is not for good prompts again, and '
        'a second refusal ends there', (tester) async {
      final library = FakeMediaLibrary(
        access: LibraryAccess.denied,
        grantOnRequest: LibraryAccess.denied,
        promptsLeft: 1,
      );
      final session = sessionOf(library);
      await session.ask();
      expect(library.requestAccessCalls, 1);
      expect(library.openSettingsCalls, 0, reason: 'the user just answered');

      await tester.pump(RequestGuard.defaultWindow);
      await session.ask();
      expect(library.openSettingsCalls, 1, reason: 'the system asks no more');
      await tester.pump(RequestGuard.defaultWindow);
    });

    testWidgets(r'$Android: a prompt answered with yes opens no settings', (
      tester,
    ) async {
      final library = FakeMediaLibrary(
        access: LibraryAccess.denied,
        promptsLeft: 1,
      );
      await sessionOf(library).ask();
      expect(library.access.value, LibraryAccess.full);
      expect(library.openSettingsCalls, 0);
      await tester.pump(RequestGuard.defaultWindow);
    });

    testWidgets(r'$IOS: a denial opens the settings without a prompt', (
      tester,
    ) async {
      final library = FakeMediaLibrary(access: LibraryAccess.denied);
      await sessionOf(library, policy: ios).ask();
      expect(library.requestAccessCalls, 0);
      expect(library.openSettingsCalls, 1);
      await tester.pump(RequestGuard.defaultWindow);
    });

    testWidgets('a burst over every request asks once', (tester) async {
      final library = FakeMediaLibrary(access: LibraryAccess.limited);
      final session = sessionOf(library, policy: ios);
      for (var i = 0; i < 3; i++) {
        unawaited(session.openSettings());
        unawaited(session.selectMore());
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(library.openSettingsCalls, 1);
      expect(library.manageSelectedCalls, 0);
      await tester.pump(RequestGuard.defaultWindow);
      await session.selectMore();
      expect(library.manageSelectedCalls, 1);
      await tester.pump(RequestGuard.defaultWindow);
    });
  });

  group('request guard', () {
    testWidgets('stays closed while a request runs, then to the end of the '
        'window', (tester) async {
      final guard = RequestGuard();
      addTearDown(guard.dispose);
      final request = Completer<void>();
      var runs = 0;
      unawaited(
        guard.run(() {
          runs++;
          return request.future;
        }),
      );
      await tester.pump(const Duration(seconds: 2));
      await guard.run(() => runs++);
      expect(runs, 1, reason: 'still under way');
      request.complete();
      await tester.pump();
      expect(guard.isClosed, isFalse);
      await guard.run(() => runs++);
      await guard.run(() => runs++);
      expect(runs, 2, reason: 'one within the window');
      await tester.pump(RequestGuard.defaultWindow);
    });

    testWidgets('a request that fails opens it again', (tester) async {
      final guard = RequestGuard(window: const Duration(milliseconds: 100));
      addTearDown(guard.dispose);
      await expectLater(
        guard.run(() => throw StateError('no')),
        throwsStateError,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(guard.isClosed, isFalse);
    });
  });
}
