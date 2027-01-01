import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

// The hook is not part of lib/: it is reached by path.
import '../../hook/src/source_hash.dart';

const _cargoToml = '[package]\nname = "x"\nversion = "1.2.3"\n';

/// Computed with an independent implementation (python hashlib) over the
/// `tinyasr-native-source-v1` listing documented in source_hash.dart, for the
/// tree the test writes.
const _knownHash =
    '765babf2e9ec370bdc73ebca4e78e33bbfbeb9aae899131536cb16236d482763';

void _write(Directory root, String path, String content) {
  File('${root.path}/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(content);
}

Directory _tree(Directory root, {bool reversed = false}) {
  final files = <String, String>{
    'Cargo.toml': _cargoToml,
    'Cargo.lock': 'b',
    'include/h.h': 'd',
    'src/x.rs': 'cc',
    'third_party/tinyasr/Cargo.toml': 'e',
    'third_party/tinyasr/include/t.h': 'f',
    'third_party/tinyasr/src/lib.rs': 'gg',
  };
  final entries = files.entries.toList();
  for (final e in reversed ? entries.reversed : entries) {
    _write(root, e.key, e.value);
  }
  return root;
}

void main() {
  late Directory temp;
  late Directory native;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('source_hash_test');
    native = Directory('${temp.path}/native')..createSync();
  });
  tearDown(() => temp.deleteSync(recursive: true));

  group('computeSourceHash', () {
    test('matches an independently computed value', () {
      _tree(native);
      _write(native, 'Cargo.toml', '[package]\nversion = "1.2.3"\n');

      expect(computeSourceHash(native), _knownHash);
    });

    test('is the same for the same tree whatever the creation order', () {
      final other = Directory('${temp.path}/other')..createSync();
      _tree(native);
      _tree(other, reversed: true);

      expect(computeSourceHash(native), computeSourceHash(other));
    });

    test('changes when one byte of a source changes', () {
      _tree(native);
      final before = computeSourceHash(native);

      _write(native, 'src/x.rs', 'cd');

      expect(computeSourceHash(native), isNot(before));
    });

    test('changes when the library it wraps changes', () {
      _tree(native);
      final before = computeSourceHash(native);

      _write(native, 'third_party/tinyasr/src/lib.rs', 'gh');

      expect(computeSourceHash(native), isNot(before));
    });

    test('changes when a file is renamed', () {
      _tree(native);
      final before = computeSourceHash(native);

      File('${native.path}/src/x.rs').renameSync('${native.path}/src/y.rs');

      expect(computeSourceHash(native), isNot(before));
    });

    test('changes when a file is added under src or include', () {
      _tree(native);
      final before = computeSourceHash(native);

      _write(native, 'include/more.h', '');

      expect(computeSourceHash(native), isNot(before));
    });

    test('does not move content between neighbouring files', () {
      // Without the length framing, "ab"+"c" and "a"+"bc" would collide.
      _tree(native);
      _write(native, 'src/a.rs', 'ab');
      _write(native, 'src/b.rs', 'c');
      final one = computeSourceHash(native);
      _write(native, 'src/a.rs', 'a');
      _write(native, 'src/b.rs', 'bc');

      expect(computeSourceHash(native), isNot(one));
    });

    test('cannot be fooled by a path that imitates the framing', () {
      // With line feeds between the fields instead of lengths before them
      // these two trees would give one listing.
      final payload = utf8.encode('fn main() {}');
      final oneFile = hashSourceListing([(path: 'a\n1\nZ\nb', bytes: payload)]);
      final twoFiles = hashSourceListing([
        (path: 'a', bytes: utf8.encode('Z')),
        (path: 'b', bytes: payload),
      ]);

      expect(oneFile, isNot(twoFiles));
    });

    test('starts from a version line, so a format change is a new hash', () {
      // An empty listing is the version line alone.
      expect(
        hashSourceListing(const []),
        sha256.convert(utf8.encode('tinyasr-native-source-v1\n')).toString(),
      );
    });

    test('counts the length of a path in bytes, not characters', () {
      // "é" is two bytes in UTF-8: 2:é 1:x, never 1:é.
      final listing = utf8.encode('tinyasr-native-source-v1\n2:\u00e91:x');
      expect(
        hashSourceListing([(path: '\u00e9', bytes: utf8.encode('x'))]),
        sha256.convert(listing).toString(),
      );
    });

    test(
      'refuses a source path with a control character',
      () {
        _tree(native);
        _write(native, 'src/a\nb.rs', 'x');

        expect(() => computeSourceHash(native), throwsFormatException);
      },
      skip: Platform.isWindows
          ? 'Windows forbids control characters in names'
          : null,
    );

    test('ignores everything that is not an input of the build', () {
      _tree(native);
      final before = computeSourceHash(native);

      _write(native, 'prebuilts.json', '{}');
      _write(native, 'tests/t.rs', 'x');
      _write(native, 'target/debug/y', 'x');
      _write(native, 'tool/source_hash.dart', 'x');

      expect(computeSourceHash(native), before);
    });
  });

  group('readCrateVersion', () {
    test('reads the package version from Cargo.toml', () {
      _tree(native);

      expect(readCrateVersion(native), '1.2.3');
    });

    test('fails when Cargo.toml has no package version', () {
      _write(native, 'Cargo.toml', '[lib]\nname = "x"\n');

      expect(() => readCrateVersion(native), throwsFormatException);
    });

    test('ignores a dependency version above the package one', () {
      _write(
        native,
        'Cargo.toml',
        '[dependencies]\nfoo = { version = "9" }\n[package]\nversion = "1.0.0"\n',
      );

      expect(readCrateVersion(native), '1.0.0');
    });
  });
}
