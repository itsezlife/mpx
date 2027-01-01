import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

// The hook is not part of lib/: it is reached by path.
import '../../hook/src/web_threads_command.dart';

void main() {
  final module = File('test/native/files/module.wasm').readAsBytesSync();
  late Directory temp;
  late HttpServer server;
  late StringBuffer out;

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('web_threads_command');
    out = StringBuffer();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) {
      request.response
        ..add(module)
        ..close().ignore();
    });
  });
  tearDown(() async {
    await server.close(force: true);
    temp.deleteSync(recursive: true);
  });

  File manifest({String? hash}) =>
      File('${temp.path}/prebuilts.json')..writeAsStringSync(
        jsonEncode({
          'schema': 1,
          'crateVersion': '0.1.0',
          'sourceHash': 'ab' * 32,
          'baseUrl': 'https://example.com/',
          'artifacts': {
            'web-threads': {
              'file': 'm.wasm',
              'sha256': hash ?? sha256.convert(module).toString(),
              'size': module.length,
            },
          },
        }),
      );

  Future<int> run(File manifest, List<String> args) => WebThreadsCommand(
    manifest: manifest,
    out: out,
    urlOf: (_, artifact) =>
        Uri.parse('http://127.0.0.1:${server.port}/${artifact.file}'),
  ).run(args);

  test('writes the published module into the folder', () async {
    final code = await run(manifest(), ['${temp.path}/web']);

    expect(code, 0, reason: '$out');
    expect(
      File('${temp.path}/web/tinyasr-threads.wasm').readAsBytesSync(),
      module,
    );
  });

  test('refuses a module of another hash and writes nothing', () async {
    final code = await run(manifest(hash: 'cd' * 32), ['${temp.path}/web']);

    expect(code, 1);
    expect('$out', contains('sha256'));
    expect(Directory('${temp.path}/web').existsSync(), isFalse);
  });

  test('says so when nothing is published', () async {
    final code = await run(File('${temp.path}/none.json'), [temp.path]);

    expect(code, 1);
    expect('$out', contains('build_web.sh'));
  });

  test('no folder is a usage error', () async {
    expect(await run(manifest(), const []), 64);
  });
}
