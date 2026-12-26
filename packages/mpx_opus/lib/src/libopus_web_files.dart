import 'package:meta/meta.dart';

/// Where a web page gets the codec's two files; other platforms do not look.
///
/// The package brings both as assets of a web build, so a host names them only
/// when it serves them from a place of its own. The worker has to come from the
/// page's own origin, as every worker does.
@immutable
final class LibopusWebFiles {
  /// Creates the locations; a null one is the package's asset.
  const LibopusWebFiles({this.worker, this.module});

  /// The worker, `mpx_opus_worker.js`. A relative one is resolved against the
  /// page's base.
  final Uri? worker;

  /// The library, `mpx_opus.wasm`, of the same version as the package.
  final Uri? module;

  @override
  bool operator ==(Object other) =>
      other is LibopusWebFiles &&
      other.worker == worker &&
      other.module == module;

  @override
  int get hashCode => Object.hash(worker, module);

  @override
  String toString() => 'LibopusWebFiles($worker, $module)';
}
