import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A page that its server isolates, in a Chrome without a window: what threads
/// of a module need, and what the test runner's own page is not.
abstract final class IsolatedPage {
  static String get _chrome =>
      Platform.environment['CHROME_EXECUTABLE'] ??
      (Platform.isMacOS
          ? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
          : 'google-chrome');

  /// Compiles [script], runs it in a page (in a worker of it when
  /// [inWorker]) with [files] by their path, and gives the JSON it posts to
  /// `/result`.
  static Future<Map<String, Object?>> run(
    String script, {
    required Map<String, File> files,
    bool inWorker = false,
    bool isIsolated = true,
  }) async {
    final work = Directory.systemTemp.createTempSync('tinyasr_page');
    final result = Completer<Map<String, Object?>>();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    Process? chrome;
    try {
      final compiled = '${work.path}/main.js';
      final compile = await Process.run(Platform.resolvedExecutable, [
        'compile',
        'js',
        '-O2',
        '-o',
        compiled,
        script,
      ]);
      if (compile.exitCode != 0) throw StateError('${compile.stdout}');
      final served = {...files, '/main.js': File(compiled)};
      server.listen((request) async {
        final response = request.response;
        if (isIsolated) {
          response.headers
            ..set('cross-origin-opener-policy', 'same-origin')
            ..set('cross-origin-embedder-policy', 'require-corp');
        }
        final path = request.uri.path;
        if (path == '/') {
          response.headers.contentType = ContentType.html;
          response.write(
            inWorker
                ? "<script>new Worker('/main.js')</script>"
                : "<script src='/main.js'></script>",
          );
        } else if (path == '/result') {
          final body = await utf8.decodeStream(request);
          if (!result.isCompleted) {
            result.complete(jsonDecode(body) as Map<String, Object?>);
          }
        } else if (served[path] case final file? when file.existsSync()) {
          response.headers.set('content-type', switch (path.split('.').last) {
            'js' => 'text/javascript',
            'wasm' => 'application/wasm',
            _ => 'application/octet-stream',
          });
          await response.addStream(file.openRead());
        } else {
          response.statusCode = HttpStatus.notFound;
        }
        await response.close();
      });
      chrome = await Process.start(_chrome, [
        '--headless=new',
        '--no-first-run',
        '--no-default-browser-check',
        // A runner of CI has no sandbox for it.
        if (Platform.isLinux) '--no-sandbox',
        '--user-data-dir=${work.path}/profile',
        'http://127.0.0.1:${server.port}/',
      ]);
      unawaited(chrome.stdout.drain<void>());
      unawaited(chrome.stderr.drain<void>());
      return await result.future.timeout(const Duration(minutes: 2));
    } finally {
      chrome?.kill();
      await chrome?.exitCode;
      await server.close(force: true);
      try {
        work.deleteSync(recursive: true);
      } on FileSystemException {
        // A process of the browser may still be writing its profile.
      }
    }
  }
}
