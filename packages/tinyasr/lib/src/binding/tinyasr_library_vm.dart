import 'package:tinyasr/src/binding/tinyasr_availability.dart';
import 'package:tinyasr/src/binding/tinyasr_symbols.dart';

/// Asks the library for its version, the one call that needs nothing.
TinyasrAvailability get $libraryAvailability {
  try {
    return TinyasrAvailable(version: tinyasr_version());
    // A library or a symbol that is not there surfaces as exactly this Error:
    // it is the answer asked for, not a bug to pass on.
    // ignore: avoid_catching_errors
  } on ArgumentError catch (error) {
    return TinyasrUnavailable('the native library is not in the app: $error');
  }
}
