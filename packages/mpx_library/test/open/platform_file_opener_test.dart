import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/src/platform/desktop_file_opener.dart';
import 'package:mpx_library/src/platform/desktop_save_writer.dart'
    show DesktopPlatform;
import 'package:mpx_library/src/platform/save_platform.dart';
import 'package:mpx_library/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('over the channel (Android, iOS, macOS)', () {
    const channel = MethodChannel('test/file_opener');
    final calls = <MethodCall>[];
    late Object? Function(MethodCall call) answer;
    late RecordingDiagnostics diagnostics;

    setUp(() {
      calls.clear();
      answer = (_) => 'opened';
      diagnostics = RecordingDiagnostics.install();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return answer(call);
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    FileOpener opener(SavePlatform platform) =>
        PlatformFileOpener.over(platform: platform, methods: channel);

    test(
      'open hands the path, the name and the type to the platform',
      () async {
        final result = await opener(
          SavePlatform.android,
        ).open('/cache/abc', name: 'report.pdf', mimeType: 'application/pdf');

        expect(result, FileOpenResult.opened);
        expect(calls.single.method, 'openFile');
        expect(calls.single.arguments, {
          'path': '/cache/abc',
          'name': 'report.pdf',
          'mimeType': 'application/pdf',
        });
        expect(diagnostics.ops, [FileOpenOp.opened]);
        expect(diagnostics.events.single.fields, {
          'platform': 'android',
          'mime': 'other',
        });
      },
    );

    test('the platform answers no handler and a missing file', () async {
      answer = (_) => 'noHandler';
      expect(
        await opener(
          SavePlatform.ios,
        ).open('/a', name: 'a.xyz', mimeType: 'application/x-xyz'),
        FileOpenResult.noHandler,
      );
      answer = (_) => 'missing';
      expect(
        await opener(
          SavePlatform.ios,
        ).open('/a', name: 'a.txt', mimeType: 'text/plain'),
        FileOpenResult.missing,
      );
      expect(diagnostics.ops, [FileOpenOp.openFailed, FileOpenOp.openFailed]);
      expect(diagnostics.events.first.fields['result'], 'noHandler');
    });

    test('a platform error is unavailable, its code reported, its message '
        'never', () async {
      answer = (_) =>
          throw PlatformException(code: 'failed', message: '/secret/path');

      final result = await opener(
        SavePlatform.android,
      ).open('/a', name: 'a.pdf', mimeType: 'application/pdf');

      expect(result, FileOpenResult.unavailable);
      final event = diagnostics.events.single;
      expect(event.op, FileOpenOp.openFailed);
      expect(event.fields['code'], 'failed');
      expect(event.toString(), isNot(contains('secret')));
    });

    test('reveal is macOS only', () async {
      expect(opener(SavePlatform.android).canReveal, isFalse);
      expect(
        await opener(SavePlatform.android).reveal('/a'),
        FileOpenResult.unavailable,
      );
      expect(calls, isEmpty);

      final mac = opener(SavePlatform.macos);
      expect(mac.canReveal, isTrue);
      expect(
        await mac.reveal('/Users/me/Downloads/a.pdf'),
        FileOpenResult.opened,
      );
      expect(calls.single.method, 'revealFile');
      expect(calls.single.arguments, {'path': '/Users/me/Downloads/a.pdf'});
      expect(diagnostics.ops.last, FileOpenOp.revealed);
    });
  });

  group('desktop processes (Windows, Linux)', () {
    late Directory temp;
    late List<(String, List<String>)> runs;
    late int exitCode;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('file_opener_test');
      runs = [];
      exitCode = 0;
    });

    tearDown(() => temp.deleteSync(recursive: true));

    DesktopFileOpener opener(DesktopPlatform platform) => DesktopFileOpener(
      platform,
      temp: Directory('${temp.path}/open'),
      run: (executable, arguments) async {
        runs.add((executable, arguments));
        return exitCode;
      },
    );

    File source(String name) =>
        File('${temp.path}/$name')..writeAsStringSync('content');

    test('a file is opened as a copy under its own name', () async {
      final file = source('8f2c1d');

      final result = await opener(
        DesktopPlatform.linux,
      ).open(file.path, name: 'notes.txt', mimeType: 'text/plain');

      expect(result, FileOpenResult.opened);
      final (executable, arguments) = runs.single;
      expect(executable, 'xdg-open');
      expect(arguments.single, endsWith('${Platform.pathSeparator}notes.txt'));
      expect(File(arguments.single).readAsStringSync(), 'content');
    });

    test('a file already named as the user knows it opens in place', () async {
      final file = source('notes.txt');

      await opener(
        DesktopPlatform.windows,
      ).open(file.path, name: 'notes.txt', mimeType: 'text/plain');

      expect(runs.single.$1, 'explorer.exe');
      expect(runs.single.$2, [file.path]);
    });

    test('a name never leaves the open folder', () async {
      final file = source('blob');

      await opener(
        DesktopPlatform.linux,
      ).open(file.path, name: '../../evil.sh', mimeType: 'text/plain');

      final opened = runs.single.$2.single;
      expect(opened, startsWith('${temp.path}/open'));
      expect(opened, endsWith('evil.sh'));
    });

    test('a missing file runs nothing', () async {
      final result = await opener(
        DesktopPlatform.linux,
      ).open('${temp.path}/gone', name: 'gone.txt', mimeType: 'text/plain');

      expect(result, FileOpenResult.missing);
      expect(runs, isEmpty);
    });

    test('xdg-open finding no app is no handler', () async {
      exitCode = 3;
      expect(
        await opener(
          DesktopPlatform.linux,
        ).open(source('a.zzz').path, name: 'a.zzz', mimeType: 'x/zzz'),
        FileOpenResult.noHandler,
      );
    });

    test('reveal selects the file in the file manager', () async {
      final file = source('saved.pdf');

      expect(
        await opener(DesktopPlatform.windows).reveal(file.path),
        FileOpenResult.opened,
      );
      expect(runs.single.$1, 'explorer.exe');
      expect(runs.single.$2, ['/select,${file.path}']);

      runs.clear();
      await opener(DesktopPlatform.linux).reveal(file.path);
      expect(runs.single.$1, 'dbus-send');
      expect(runs.single.$2, contains('array:string:${file.uri}'));
    });

    test(
      'reveal falls back to the folder when no file manager answers',
      () async {
        final file = source('saved.pdf');
        exitCode = 1;

        await opener(DesktopPlatform.linux).reveal(file.path);

        expect(runs.map((run) => run.$1), ['dbus-send', 'xdg-open']);
        expect(runs.last.$2, [temp.path]);
      },
    );
  });

  group('the fake', () {
    test('records each open and answers what the test scripts', () async {
      final fake = FakeFileOpener()..result = FileOpenResult.noHandler;

      expect(
        await fake.open('/a', name: 'a.pdf', mimeType: 'application/pdf'),
        FileOpenResult.noHandler,
      );
      expect(fake.opens.single, (
        path: '/a',
        name: 'a.pdf',
        mimeType: 'application/pdf',
      ));
      expect(await fake.reveal('/b'), FileOpenResult.noHandler);
      expect(fake.reveals, ['/b']);
    });
  });
}

/// The ops of the recorded events, in order.
extension on RecordingDiagnostics {
  List<DiagnosticOp> get ops => [for (final event in events) event.op];
}
