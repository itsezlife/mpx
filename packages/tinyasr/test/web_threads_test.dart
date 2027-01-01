/// The module with threads, in a page its server isolates. It needs Chrome and
/// what `native/tool/build_web.sh` builds, so it is run by itself:
/// `dart test test/web_threads_test.dart`.
@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:tinyasr/src/web/tinyasr_web_build.dart';

import 'support/isolated_page.dart';

void main() {
  final models = Platform.environment['TINYASR_TEST_MODELS'];
  final threads = File('native/.build/tinyasr-threads.wasm');

  Map<String, File> files(Directory work) {
    // The module as another version of the package would have built it.
    final bytes = threads.readAsBytesSync();
    final at = String.fromCharCodes(bytes).indexOf(TinyasrWebBuild.sources);
    final stale = File('${work.path}/stale.wasm')
      ..writeAsBytesSync([...bytes]..[at] = 'z'.codeUnitAt(0));
    return {
      '/assets/tinyasr.wasm': File('lib/assets/tinyasr.wasm'),
      '/assets/tinyasr_thread.js': File('lib/assets/tinyasr_thread.js'),
      '/assets/tinyasr_worker.js': File('lib/assets/tinyasr_worker.js'),
      '/tinyasr-threads.wasm': threads,
      '/stale.wasm': stale,
      '/files/two_sentences.s16': File('test/files/two_sentences.s16'),
      if (models != null)
        for (final name in ['en-ru-uk.tzf', 'silero_vad.onnx'])
          '/models/$name': File('$models/$name'),
    };
  }

  late Directory work;
  setUp(() => work = Directory.systemTemp.createTempSync('tinyasr_threads'));
  tearDown(() => work.deleteSync(recursive: true));

  test(
    'a worker of an isolated page has threads',
    () async {
      final result = await IsolatedPage.run(
        'test/web/threads_worker.dart',
        files: files(work),
        inWorker: true,
      );
      printOnFailure('$result');
      expect(result['error'], isNull);
      expect(result['version'], 10);
      expect(result['oneThreadBecause'], isNull);
      expect(result['stale'], contains('of another version'));
      expect(result['noThread'], contains('/nowhere.js'));
      if (models == null) return;
      expect(result['text1'], contains('документы'));
      expect(result['text2'], result['text1']);
      expect(result['text3'], result['text1']);
      // For whoever reads the log: a runner's processor proves nothing.
      // ignore: avoid_print
      print('ms: ${result['ms1']}, ${result['ms2']}, ${result['ms3']}');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'a recogniser of an isolated page has threads and never holds it',
    () async {
      final result = await IsolatedPage.run(
        'test/web/recognizer_page.dart',
        files: files(work),
      );
      printOnFailure('$result');
      expect(result['error'], isNull);
      expect(result['availability'], 'TinyasrAvailable(version: 10)');
      if (models == null) return;
      expect(result['isDone'], isTrue);
      expect(result['text'], contains('документы'));
      // A step of the library takes longer than this.
      expect(result['longestGapMs'], lessThan(50));
      // ignore: avoid_print
      print(
        'load ${result['loadMs']} ms, ${result['soundMs']} ms of sound in '
        '${result['fileMs']} ms, the page waited ${result['longestGapMs']} ms',
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'a page that is not isolated goes on with one',
    () async {
      final result = await IsolatedPage.run(
        'test/web/threads_worker.dart',
        files: files(work),
        inWorker: true,
        isIsolated: false,
      );
      expect(result['error'], isNull);
      expect(result['oneThreadBecause'], contains('not isolated'));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
