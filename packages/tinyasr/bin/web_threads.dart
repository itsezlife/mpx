/// Fetches the WebAssembly module with threads, pinned by its hash, into a
/// folder the host serves:
///
/// ```sh
/// dart run tinyasr:web_threads web/
/// ```
library;

import 'dart:io';
import 'dart:isolate';

import '../hook/src/web_threads_command.dart';

Future<void> main(List<String> args) async {
  // Not from the script: pub runs a compiled copy kept elsewhere.
  final library = await Isolate.resolvePackageUri(
    Uri.parse('package:tinyasr/tinyasr.dart'),
  );
  exitCode = await WebThreadsCommand(
    manifest: File.fromUri(library!.resolve('../native/prebuilts.json')),
    out: stdout,
  ).run(args);
}
