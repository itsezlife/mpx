import 'package:tinyasr/src/library/tinyasr_cpu_vm.dart'
    if (dart.library.js_interop) 'package:tinyasr/src/library/tinyasr_cpu_js.dart';

/// The processor's cores, for holding recognition to some of them.
///
/// A phone's cores differ several times in speed. The library's steps are
/// short, which looks like little work, so the system leaves them on a slow
/// core; and each step waits for its slowest thread.
///
/// Which cores are worth it is the caller's to say; this only tells their
/// speeds and holds a thread to them.
abstract final class TinyasrCpu {
  /// How fast each core is, by its number, as the system rates them (1024 for
  /// the fastest); empty where it does not say: on all but Android and Linux,
  /// and there on processors whose cores are alike.
  ///
  /// It reads a small file for each core: keep the answer.
  static List<int> get capacities => $capacities;

  /// Whether [holding] does anything here: on Android and Linux.
  static bool get canHold => $canHold;

  /// The cores the calling thread may run on; empty where it cannot be told.
  static Set<int> get allowed => $allowed;

  /// Runs [body] with the calling thread held to [cores], and lets it go
  /// after. The threads the library starts in it stay held to them for good.
  ///
  /// [body] has to be synchronous: an isolate may go on on another thread after
  /// every `await`. Where the system cannot or will not do it, [body] runs as
  /// it would without.
  static T holding<T>(Set<int> cores, T Function() body) {
    assert(
      body is Never Function() || body is! Future<Object?> Function(),
      'the thread is let go at the first await of an asynchronous body',
    );
    return cores.isEmpty ? body() : $holding(cores, body);
  }
}
