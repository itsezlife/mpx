import 'dart:io';

import 'package:test/test.dart';

// The tool is not part of lib/: it is reached by path.
import '../../native/tool/check_exports.dart';

const _files = 'test/native/files';

void main() {
  group('exportedNames', () {
    for (final file in [
      'elf64.so',
      'elf32.so',
      'macho.dylib',
      'pe.dll',
      'module.wasm',
    ]) {
      test('reads what $file exports and not what it keeps to itself', () {
        final names = exportedNames(File('$_files/$file').readAsBytesSync());

        expect(names, containsAll(['tinyasr_one', 'tinyasr_two']));
        expect(names, isNot(contains('tinyasr_hidden')));
      });
    }

    test('refuses a file of no known format', () {
      expect(
        () => exportedNames(File('$_files/make.sh').readAsBytesSync()),
        throwsFormatException,
      );
    });

    test('refuses a file that was cut short', () {
      final whole = File('$_files/elf64.so').readAsBytesSync();

      expect(
        () => exportedNames(whole.sublist(0, whole.length ~/ 2)),
        throwsFormatException,
      );
    });
  });

  group('declaredFunctions', () {
    test('finds a function over several lines, and no type or comment', () {
      expect(
        declaredFunctions('''
/* tinyasr_in_a_comment(m) is no function. */
// nor is tinyasr_in_a_line(m);
typedef struct tinyasr_models tinyasr_models;
typedef void (*tinyasr_task)(void *ctx, size_t i);
typedef void (*tinyasr_parallel_for)(void *user, tinyasr_task task);
tinyasr_models *tinyasr_load(const uint8_t *asr, size_t asr_len,
                             char *err, size_t err_len);
void tinyasr_set_parallel_for(tinyasr_models *m, tinyasr_parallel_for f);
double (*tinyasr_clock(void))(void);
'''),
        {'tinyasr_load', 'tinyasr_set_parallel_for', 'tinyasr_clock'},
      );
    });

    test('leaves out what another platform declares', () {
      const header = '''
#ifndef H
#define H
int tinyasr_all(void);
#ifdef __wasm__
int tinyasr_wasm(void);
#ifdef __wasm_atomics__
int tinyasr_threads(void);
#endif
#endif
int tinyasr_last(void);
#endif
''';

      expect(declaredFunctions(header), {'tinyasr_all', 'tinyasr_last'});
      expect(declaredFunctions(header, defined: {'__wasm__'}), {
        'tinyasr_all',
        'tinyasr_wasm',
        'tinyasr_last',
      });
      expect(
        declaredFunctions(header, defined: {'__wasm__', '__wasm_atomics__'}),
        contains('tinyasr_threads'),
      );
    });

    test('the headers declare the whole API, the parallel_for among it', () {
      final native = headerFunctions(Directory('native'), 'macos-arm64');

      // Counted in the headers by hand: 26 and 13.
      expect(native.where((n) => n.startsWith('tinyasr_')), hasLength(26));
      expect(native.where((n) => n.startsWith('tinylid_')), hasLength(13));
      expect(
        native,
        containsAll(['tinyasr_set_parallel_for', 'tinylid_set_parallel_for']),
      );
    });
  });

  group('exportProblems', () {
    test('has nothing to say of a library that exports what is declared', () {
      expect(
        exportProblems(
          declared: {'tinyasr_a', 'tinylid_b'},
          exported: {'tinyasr_a', 'tinylid_b', 'rust_eh_personality'},
        ),
        isEmpty,
      );
    });

    test('names a function that is missing and one no header knows', () {
      expect(
        exportProblems(
          declared: {'tinyasr_a', 'tinyasr_set_parallel_for'},
          exported: {'tinyasr_a', 'tinyasr_new'},
        ),
        [
          'tinyasr_set_parallel_for is declared and not exported',
          'tinyasr_new is exported and in no header',
        ],
      );
    });
  });
}
