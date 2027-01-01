import 'package:tinyasr/src/binding/tinyasr_availability.dart';

/// A page has no library to ask at once: its module has to be fetched first.
TinyasrAvailability get $libraryAvailability => const TinyasrUnavailable(
  'the client does not load the WebAssembly module yet',
);
