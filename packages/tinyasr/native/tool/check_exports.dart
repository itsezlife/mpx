/// Compares the functions a built library exports with the ones the headers
/// declare, both ways. From the package root:
///
/// ```sh
/// dart native/tool/check_exports.dart <library> <key>
/// ```
///
/// `<key>` is a manifest key (`android-arm64`, ...) or one of the web's builds
/// (`web`, `web-threads`), which declare more. Exits 0 when they agree, 1 with
/// a line for each difference, 64 for a usage error.
///
/// The files are read here and not by `nm`: one machine builds the libraries
/// of several systems, and none has the tool of each.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../hook/src/targets.dart';

const _headers = [
  'third_party/tinyasr/include/tinyasr.h',
  'third_party/tinyasr/include/tinylid.h',
  'include/tinyasr_web.h',
];

/// What the two web builds define in the headers, and what a page needs of
/// them that no header can declare: the memory, or the means to give a worker
/// its own stack and thread-local storage.
const _web = {
  'web': (defined: {'__wasm__'}, runtime: {'memory'}),
  'web-threads': (
    defined: {'__wasm__', '__wasm_atomics__'},
    runtime: {
      '__wasm_init_tls',
      '__tls_size',
      '__tls_align',
      '__stack_pointer',
    },
  ),
};

void main(List<String> args) {
  exitCode = runCheckExports(
    args,
    native: File.fromUri(Platform.script).parent.parent,
    out: stdout,
  );
}

/// The command line of this tool; returns the exit code.
int runCheckExports(
  List<String> args, {
  required Directory native,
  required StringSink out,
}) {
  final keys = [...TinyasrTarget.keys, ..._web.keys];
  if (args.length != 2 || !keys.contains(args[1])) {
    out.writeln(
      'usage: dart native/tool/check_exports.dart <library> <key>\n'
      '  keys: ${keys.join(', ')}',
    );
    return 64;
  }
  final problems = libraryExportProblems(
    File(args[0]).readAsBytesSync(),
    native: native,
    key: args[1],
  );
  if (problems.isEmpty) {
    out.writeln('${args[1]}: every function of the headers is exported');
    return 0;
  }
  for (final problem in problems) {
    out.writeln('${args[1]}: $problem');
  }
  return 1;
}

/// What differs between [library] and the headers under [native] for [key].
List<String> libraryExportProblems(
  Uint8List library, {
  required Directory native,
  required String key,
}) => exportProblems(
  declared: {...headerFunctions(native, key), ...?_web[key]?.runtime},
  exported: exportedNames(library),
);

/// Every function the headers under [native] declare for [key].
Set<String> headerFunctions(Directory native, String key) => {
  for (final header in _headers)
    ...declaredFunctions(
      File('${native.path}/$header').readAsStringSync(),
      defined: _web[key]?.defined ?? const {},
    ),
};

/// A line for each name of [declared] that is not in [exported], and for each
/// of the library's own names in [exported] that no header declares. Names
/// with another prefix are the toolchain's.
List<String> exportProblems({
  required Set<String> declared,
  required Set<String> exported,
}) => [
  for (final name in declared)
    if (!exported.contains(name)) '$name is declared and not exported',
  for (final name in exported)
    if (_ours.hasMatch(name) && !declared.contains(name))
      '$name is exported and in no header',
];

final _ours = RegExp('^tiny(asr|lid)_');

// --- Headers ---------------------------------------------------------------

final _comment = RegExp(r'/\*.*?\*/|//[^\n]*', dotAll: true);
final _function = RegExp(r'\b(tiny(?:asr|lid)_\w+)\s*\(');
final _ifdef = RegExp(r'^\s*#\s*ifdef\s+(\w+)');
final _if = RegExp(r'^\s*#\s*if');
final _endif = RegExp(r'^\s*#\s*endif');

/// The functions [header] declares when the macros [defined] are.
///
/// Knows the little C of these headers: `#ifdef` of a platform without an
/// `#else`. Any other condition, such as an include guard, counts as true.
Set<String> declaredFunctions(String header, {Set<String> defined = const {}}) {
  final names = <String>{};
  // Whether the lines inside each open condition count.
  final conditions = <bool>[];
  for (final line in header.replaceAll(_comment, '').split('\n')) {
    if (_ifdef.firstMatch(line) case final match?) {
      final macro = match.group(1)!;
      conditions.add(defined.contains(macro) || macro == '__cplusplus');
    } else if (_if.hasMatch(line)) {
      conditions.add(true);
    } else if (_endif.hasMatch(line)) {
      conditions.removeLast();
    } else if (!conditions.contains(false)) {
      for (final match in _function.allMatches(line)) {
        names.add(match.group(1)!);
      }
    }
  }
  return names;
}

// --- Libraries -------------------------------------------------------------

/// The names [library] exports: an ELF, a thin 64-bit Mach-O, a PE or a
/// WebAssembly file. Throws [FormatException] for anything else and for a
/// file that is cut short.
Set<String> exportedNames(Uint8List library) {
  final data = ByteData.sublistView(library);
  try {
    return switch (data.getUint32(0, Endian.little)) {
      0x464c457f => _elfExports(data),
      0xfeedfacf => _machOExports(data),
      0x6d736100 => _wasmExports(data),
      final magic when magic & 0xffff == 0x5a4d => _peExports(data),
      _ => throw const FormatException('not a library of a known format'),
    };
    // Reading past the end is how a file that is cut short shows itself; every
    // read checked by hand would say the same in ten times the code.
    // ignore: avoid_catching_errors
  } on RangeError catch (e) {
    throw FormatException('the library is cut short: $e');
  }
}

/// The text at [at] up to its zero byte.
String _text(ByteData data, int at) {
  var end = at;
  while (data.getUint8(end) != 0) {
    end++;
  }
  return utf8.decode(Uint8List.sublistView(data, at, end));
}

/// The defined global symbols of the dynamic symbol table.
Set<String> _elfExports(ByteData data) {
  const little = Endian.little;
  const dynamicSymbols = 11; // SHT_DYNSYM
  final is64 = data.getUint8(4) == 2;
  int word(int at) =>
      is64 ? data.getUint64(at, little) : data.getUint32(at, little);
  final sections = word(is64 ? 0x28 : 0x20);
  final sectionSize = data.getUint16(is64 ? 0x3a : 0x2e, little);
  final sectionCount = data.getUint16(is64 ? 0x3c : 0x30, little);
  int section(int i) => sections + sectionSize * i;
  int offsetOf(int header) => word(header + (is64 ? 0x18 : 0x10));

  final names = <String>{};
  for (var i = 0; i < sectionCount; i++) {
    final header = section(i);
    if (data.getUint32(header + 4, little) != dynamicSymbols) continue;
    final symbols = offsetOf(header);
    final size = word(header + (is64 ? 0x20 : 0x14));
    final strings = offsetOf(
      section(data.getUint32(header + (is64 ? 0x28 : 0x18), little)),
    );
    final symbolSize = is64 ? 24 : 16;
    for (var at = symbols; at < symbols + size; at += symbolSize) {
      final binding = data.getUint8(at + (is64 ? 4 : 12)) >> 4;
      final visibility = data.getUint8(at + (is64 ? 5 : 13)) & 3;
      final definedIn = data.getUint16(at + (is64 ? 6 : 14), little);
      // Global or weak, defined here, default or protected.
      if (binding == 0 || definedIn == 0) continue;
      if (visibility != 0 && visibility != 3) continue;
      names.add(_text(data, strings + data.getUint32(at, little)));
    }
  }
  return names;
}

/// The external symbols of the symbol table that are defined here, without
/// the underscore C names carry on this platform.
Set<String> _machOExports(ByteData data) {
  const little = Endian.little;
  const symbolTable = 2; // LC_SYMTAB
  final names = <String>{};
  final commands = data.getUint32(16, little);
  var at = 32;
  for (var i = 0; i < commands; i++) {
    if (data.getUint32(at, little) == symbolTable) {
      final symbols = data.getUint32(at + 8, little);
      final count = data.getUint32(at + 12, little);
      final strings = data.getUint32(at + 16, little);
      for (var s = symbols; s < symbols + 16 * count; s += 16) {
        final type = data.getUint8(s + 4);
        final external = type & 0x01 != 0 && type & 0x10 == 0;
        final debug = type & 0xe0 != 0;
        final undefined = type & 0x0e == 0;
        if (!external || debug || undefined) continue;
        final name = _text(data, strings + data.getUint32(s, little));
        names.add(name.startsWith('_') ? name.substring(1) : name);
      }
    }
    at += data.getUint32(at + 4, little);
  }
  return names;
}

/// The names of the export directory.
Set<String> _peExports(ByteData data) {
  const little = Endian.little;
  final coff = data.getUint32(0x3c, little) + 4;
  final sectionCount = data.getUint16(coff + 2, little);
  final optional = coff + 20;
  final sections = optional + data.getUint16(coff + 16, little);
  if (data.getUint16(optional, little) != 0x20b) {
    throw const FormatException('not a 64-bit PE file');
  }

  // An address in memory as an offset in the file.
  int offset(int address) {
    for (var i = 0; i < sectionCount; i++) {
      final header = sections + 40 * i;
      final start = data.getUint32(header + 12, little);
      final size = data.getUint32(header + 16, little);
      if (address >= start && address < start + size) {
        return data.getUint32(header + 20, little) + address - start;
      }
    }
    throw FormatException('no section holds the address $address');
  }

  final directory = data.getUint32(optional + 112, little);
  if (directory == 0) return const {};
  final exports = offset(directory);
  final count = data.getUint32(exports + 24, little);
  if (count == 0) return const {};
  final table = offset(data.getUint32(exports + 32, little));
  return {
    for (var i = 0; i < count; i++)
      _text(data, offset(data.getUint32(table + 4 * i, little))),
  };
}

/// The names of the export section.
Set<String> _wasmExports(ByteData data) {
  const exportSection = 7;
  var at = 8;
  // An unsigned number, seven bits to a byte.
  int number() {
    var value = 0;
    for (var shift = 0; ; shift += 7) {
      final byte = data.getUint8(at++);
      value |= (byte & 0x7f) << shift;
      if (byte & 0x80 == 0) return value;
    }
  }

  final names = <String>{};
  while (at < data.lengthInBytes) {
    final section = data.getUint8(at++);
    final size = number();
    if (section != exportSection) {
      at += size;
      continue;
    }
    for (var left = number(); left > 0; left--) {
      final length = number();
      names.add(utf8.decode(Uint8List.sublistView(data, at, at + length)));
      at += length + 1; // and what kind it is
      number(); // and which one
    }
    return names;
  }
  return names;
}
