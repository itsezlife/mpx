import 'package:tinyasr/src/binding/tinyasr_availability.dart';
import 'package:tinyasr/src/binding/tinyasr_library_vm.dart'
    if (dart.library.js_interop) 'package:tinyasr/src/binding/tinyasr_library_js.dart';

/// The library the build hook put into the app.
abstract final class TinyasrLibrary {
  /// Whether the library is there. Never throws: a build that found no library
  /// only warns, and this is where the app learns of it.
  static TinyasrAvailability get availability => $libraryAvailability;
}
