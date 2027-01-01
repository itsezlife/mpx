import 'package:meta/meta.dart';
import 'package:tinyasr/src/binding/tinyasr_binding.dart';
import 'package:tinyasr/src/binding/tinyasr_binding_vm.dart'
    if (dart.library.js_interop) 'package:tinyasr/src/binding/tinyasr_binding_js.dart';
import 'package:tinyasr/src/library/tinyasr_availability.dart';
import 'package:tinyasr/src/library/tinyasr_exception.dart';
import 'package:tinyasr/src/library/tinyasr_model_data.dart';
import 'package:tinyasr/src/library/tinyasr_models.dart';
import 'package:tinyasr/src/library/tinylid_model.dart';
import 'package:tinyasr/src/web/tinyasr_web_files.dart';

/// The library itself: its C API, call for call, typed and with its lifetimes
/// held.
///
/// **Every call runs to its end on the thread that makes it**, a load or a
/// piece of a recording for a good part of a second: for an app there is
/// `TinyasrRecognizer`, which has an isolate for it. This layer is for code
/// that brings its own.
///
/// What was opened is closed by hand, in any order that leaves nothing running
/// without its models; the other order is a [StateError]. What is dropped
/// unclosed is released some time later.
final class TinyasrLibrary {
  TinyasrLibrary._(this._binding);

  /// The library over [binding], for a test.
  @visibleForTesting
  TinyasrLibrary.over(this._binding);

  final TinyasrBinding _binding;

  /// Whether the library is there. Never throws: a build that found no library
  /// only warns, and this is where the app learns of it.
  ///
  /// In a page it says whether the browser can run the module; whether the
  /// module can be fetched is for [open] to find out.
  static TinyasrAvailability get availability => $libraryAvailability;

  /// Opens the library.
  ///
  /// A page fetches the module named by [web]. With [webThreads] above 1 it
  /// takes the one with threads where it can: in a worker of a page the server
  /// isolates, from a host that serves it ([TinyasrWebFiles.threads]).
  /// Elsewhere it goes on with one thread, and [oneThreadBecause] says why.
  /// Other platforms look at neither.
  ///
  /// Throws a [TinyasrException] of [TinyasrFault.library] when there is none.
  static Future<TinyasrLibrary> open({
    TinyasrWebFiles web = const TinyasrWebFiles(),
    int webThreads = 1,
  }) async =>
      TinyasrLibrary._(await $openLibrary(web: web, threads: webThreads));

  /// The library's own number: which model files it reads.
  late final int version = _binding.version();

  /// Why models have one thread whatever is set, or null when they may have
  /// more.
  String? get oneThreadBecause => _binding.oneThreadBecause;

  /// Loads a [recognizer] (`.tzf`) with the [voiceDetector]
  /// (`silero_vad.onnx`) it cannot do without.
  ///
  /// Throws a [TinyasrException] that names the file it refused.
  TinyasrModels loadModels({
    required TinyasrModelData recognizer,
    required TinyasrModelData voiceDetector,
  }) => TinyasrModels.load(
    _binding,
    recognizer: recognizer,
    voiceDetector: voiceDetector,
  );

  /// Loads a language identifier (`tinylid.bin`).
  ///
  /// Throws a [TinyasrException] of [TinyasrFault.identifier].
  TinylidModel loadIdentifier(TinyasrModelData model) =>
      TinylidModel.load(_binding, model);

  /// The seam below, for this package's own engine.
  @internal
  TinyasrBinding get binding => _binding;
}
