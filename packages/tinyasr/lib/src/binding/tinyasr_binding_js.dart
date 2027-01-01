import 'package:tinyasr/src/binding/tinyasr_binding.dart';
import 'package:tinyasr/src/library/tinyasr_availability.dart';
import 'package:tinyasr/src/library/tinyasr_exception.dart';
import 'package:tinyasr/src/web/tinyasr_web_files.dart';

/// A page has no library to ask at once: its module has to be fetched first.
TinyasrAvailability get $libraryAvailability => const TinyasrUnavailable(
  'the client does not load the WebAssembly module yet',
);

/// Not yet.
Future<TinyasrBinding> $openLibrary({
  required TinyasrWebFiles web,
  required int threads,
}) async => throw const TinyasrException(
  TinyasrFault.library,
  'the client does not load the WebAssembly module yet',
);
