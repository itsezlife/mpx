import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'package:tinyasr/src/web/tinyasr_web_build.dart';

import '../../hook/src/source_hash.dart';

void main() {
  test('the client takes modules of the sources in the package', () {
    expect(
      TinyasrWebBuild.sources,
      computeSourceHash(Directory('native')),
      reason:
          'after a change under native/ write the new hash here and commit '
          'the tinyasr-wasm artifact of the *tinyasr library* workflow',
    );
  });

  test('the scripts are the ones the client asks a browser for', () {
    for (final (name, hash) in [
      ('worker', TinyasrWebBuild.worker),
      ('thread', TinyasrWebBuild.thread),
    ]) {
      expect(
        '${sha256.convert(File('lib/assets/tinyasr_$name.js').readAsBytesSync())}',
        hash,
        reason: 'run tool/build_worker.sh and commit what it writes',
      );
    }
  });
}
