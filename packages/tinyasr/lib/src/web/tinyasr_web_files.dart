import 'package:meta/meta.dart';

/// Where a page gets the files of this package; other platforms do not look.
///
/// A Flutter web build has all but [threads] among its assets, so a host names
/// them only when it serves them from a place of its own. A relative address is
/// resolved against the page's base. All have to come from the page's own
/// origin, and from the same version of this package.
@immutable
final class TinyasrWebFiles {
  /// Creates the locations.
  const TinyasrWebFiles({this.module, this.threads, this.thread, this.worker});

  /// The module with one thread, `tinyasr.wasm`; the package's asset when null.
  final Uri? module;

  /// The module with threads, which `dart run tinyasr:web_threads` puts among
  /// the files a host serves; `tinyasr-threads.wasm` at the page's base when
  /// null.
  final Uri? threads;

  /// The worker each more thread runs in, `tinyasr_thread.js`; the package's
  /// asset when null.
  final Uri? thread;

  /// The worker of a recogniser, `tinyasr_worker.js`; the package's asset when
  /// null.
  final Uri? worker;

  @override
  bool operator ==(Object other) =>
      other is TinyasrWebFiles &&
      other.module == module &&
      other.threads == threads &&
      other.thread == thread &&
      other.worker == worker;

  @override
  int get hashCode => Object.hash(module, threads, thread, worker);

  @override
  String toString() => 'TinyasrWebFiles($module, $threads, $thread, $worker)';
}
