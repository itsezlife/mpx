import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

// The hook is not part of lib/: it is reached by path.
import '../../hook/src/prebuilt_manifest.dart';
import '../../hook/src/targets.dart';
import '../../hook/src/web_threads.dart';

final _hash = 'ab' * 32;
final _other = 'cd' * 32;

String _manifest({
  Object? schema = 1,
  Object? crateVersion = '0.1.0',
  Object? sourceHash,
  Object? baseUrl = 'https://example.com/libraries/',
  Object? artifacts,
  Map<String, Object?> extra = const {},
}) => jsonEncode({
  'schema': schema,
  'crateVersion': crateVersion,
  'sourceHash': sourceHash ?? _hash,
  'baseUrl': baseUrl,
  'artifacts':
      artifacts ??
      {
        'macos-arm64': {
          'file': 'libtinyasr_ffi.dylib',
          'sha256': _other,
          'size': 12,
        },
      },
  ...extra,
});

void main() {
  group('PrebuiltManifest.parse', () {
    test('reads a valid manifest', () {
      final manifest = PrebuiltManifest.parse(_manifest());

      expect(manifest.crateVersion, '0.1.0');
      expect(manifest.sourceHash, _hash);
      expect(manifest.baseUrl, Uri.parse('https://example.com/libraries/'));
      final artifact = manifest.artifactFor('macos-arm64')!;
      expect(artifact.file, 'libtinyasr_ffi.dylib');
      expect(artifact.sha256, _other);
      expect(artifact.size, 12);
      expect(manifest.artifactFor('linux-x64'), isNull);
    });

    test('an empty manifest is valid and means no prebuilt', () {
      final manifest = PrebuiltManifest.parse(
        _manifest(baseUrl: '', artifacts: <String, Object?>{}),
      );

      expect(manifest.baseUrl, isNull);
      expect(manifest.artifacts, isEmpty);
      expect(manifest.artifactFor('macos-arm64'), isNull);
    });

    test('resolves an artifact against baseUrl', () {
      final manifest = PrebuiltManifest.parse(_manifest());

      expect(
        manifest.urlOf(manifest.artifactFor('macos-arm64')!),
        Uri.parse('https://example.com/libraries/libtinyasr_ffi.dylib'),
      );
    });

    test('accepts the file names a build produces', () {
      for (final name in [
        'libtinyasr_ffi-ios-arm64-simulator.dylib',
        'a.b_c-D9',
      ]) {
        final manifest = PrebuiltManifest.parse(
          _manifest(
            artifacts: {
              'macos-arm64': {'file': name, 'sha256': _other, 'size': 1},
            },
          ),
        );
        expect(manifest.artifactFor('macos-arm64')!.file, name);
      }
    });

    test('appends the file name to a baseUrl with a path of its own', () {
      final manifest = PrebuiltManifest.parse(
        _manifest(baseUrl: 'https://example.com/a%20b/releases/v1/'),
      );

      expect(
        manifest.urlOf(manifest.artifactFor('macos-arm64')!).toString(),
        'https://example.com/a%20b/releases/v1/libtinyasr_ffi.dylib',
      );
    });

    test('has no url when baseUrl is empty', () {
      final manifest = PrebuiltManifest.parse(_manifest(baseUrl: ''));

      expect(manifest.urlOf(manifest.artifactFor('macos-arm64')!), isNull);
    });

    test('ignores keys it does not know, at any level', () {
      final manifest = PrebuiltManifest.parse(
        _manifest(
          extra: {'future': 1},
          artifacts: {
            'macos-arm64': {
              'file': 'a.dylib',
              'sha256': _other,
              'size': 1,
              'signature': 'x',
            },
            'plan9-mips': {'file': 'z', 'sha256': _other, 'size': 1},
          },
        ),
      );

      expect(manifest.artifactFor('macos-arm64')!.file, 'a.dylib');
    });

    final rejected = <String, String>{
      'not json': 'nope',
      'not an object': '[]',
      'wrong schema': _manifest(schema: 2),
      'missing schema': _manifest(schema: null),
      'sourceHash with non-hex': _manifest(sourceHash: 'zz' * 32),
      'sourceHash too short': _manifest(sourceHash: 'ab'),
      'sourceHash in upper case': _manifest(sourceHash: 'AB' * 32),
      'relative baseUrl': _manifest(baseUrl: 'libraries/'),
      'http baseUrl': _manifest(baseUrl: 'http://example.com/libraries/'),
      'baseUrl without trailing slash': _manifest(
        baseUrl: 'https://example.com/libraries',
      ),
      'artifact sha256 with non-hex': _manifest(
        artifacts: {
          'macos-arm64': {'file': 'a', 'sha256': 'g' * 64, 'size': 1},
        },
      ),
      'artifact size zero': _manifest(
        artifacts: {
          'macos-arm64': {'file': 'a', 'sha256': _other, 'size': 0},
        },
      ),
      'artifact size not an int': _manifest(
        artifacts: {
          'macos-arm64': {'file': 'a', 'sha256': _other, 'size': '1'},
        },
      ),
      'artifact file that climbs out': _manifest(
        artifacts: {
          'macos-arm64': {'file': '../a', 'sha256': _other, 'size': 1},
        },
      ),
      'artifact file with a separator': _manifest(
        artifacts: {
          'macos-arm64': {'file': 'x/a', 'sha256': _other, 'size': 1},
        },
      ),
      'artifact file with a leading dot': _manifest(
        artifacts: {
          'macos-arm64': {'file': '.hidden', 'sha256': _other, 'size': 1},
        },
      ),
      'artifact file with a double dot inside': _manifest(
        artifacts: {
          'macos-arm64': {'file': 'a..b', 'sha256': _other, 'size': 1},
        },
      ),
      'artifact file with a space': _manifest(
        artifacts: {
          'macos-arm64': {'file': 'a b', 'sha256': _other, 'size': 1},
        },
      ),
      'artifact file with a percent sign': _manifest(
        artifacts: {
          'macos-arm64': {'file': 'a%2e', 'sha256': _other, 'size': 1},
        },
      ),
      'artifact file with a colon': _manifest(
        artifacts: {
          'macos-arm64': {'file': 'a:b', 'sha256': _other, 'size': 1},
        },
      ),
      'artifact file with a backslash': _manifest(
        artifacts: {
          'macos-arm64': {'file': r'a\b', 'sha256': _other, 'size': 1},
        },
      ),
      'artifact file with a non-ASCII letter': _manifest(
        artifacts: {
          'macos-arm64': {'file': 'caf\u00e9', 'sha256': _other, 'size': 1},
        },
      ),
      'artifact file with a query': _manifest(
        artifacts: {
          'macos-arm64': {'file': 'a?x=1', 'sha256': _other, 'size': 1},
        },
      ),
      'artifact file with a newline': _manifest(
        artifacts: {
          'macos-arm64': {'file': 'a\nb', 'sha256': _other, 'size': 1},
        },
      ),
      'artifact file with only dots': _manifest(
        artifacts: {
          'macos-arm64': {'file': '..', 'sha256': _other, 'size': 1},
        },
      ),
      'artifact file with an empty name': _manifest(
        artifacts: {
          'macos-arm64': {'file': '', 'sha256': _other, 'size': 1},
        },
      ),
      'artifact missing file': _manifest(
        artifacts: {
          'macos-arm64': {'sha256': _other, 'size': 1},
        },
      ),
    };
    rejected.forEach((name, source) {
      test('rejects $name', () {
        expect(() => PrebuiltManifest.parse(source), throwsFormatException);
      });
    });
  });

  test('the committed native/prebuilts.json names a release of this '
      'repository with a file for every key', () {
    final file = File('native/prebuilts.json');
    // Absent until the first release; the hook then compiles.
    if (!file.existsSync()) return markTestSkipped('nothing is published');

    final manifest = PrebuiltManifest.parse(file.readAsStringSync());

    expect(
      manifest.baseUrl.toString(),
      startsWith('https://github.com/itsezlife/mpx/releases/download/'),
    );
    expect(
      manifest.artifacts.keys,
      unorderedEquals([...TinyasrTarget.keys, WebThreads.key]),
    );
  });
}
