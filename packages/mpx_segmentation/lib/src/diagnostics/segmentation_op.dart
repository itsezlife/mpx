import 'package:mpx_core/mpx_core.dart';

/// The package's diagnostics operations, category `segmentation`.
///
/// | Op | Level | Fields |
/// | --- | --- | --- |
/// | [looked] | info | `state` (`available`, `preparing`, `unavailable`), `code` when the look failed |
/// | [segmented] | debug | `width`, `height`, `instances`, `milliseconds` |
/// | [failed] | error, or debug while segmentation is not available | `code` |
enum SegmentationOp implements DiagnosticOp {
  /// A look whether segmentation is there came to its answer.
  looked,

  /// A still was segmented.
  segmented,

  /// A still could not be segmented; the caller got the failure.
  failed;

  @override
  String get category => 'segmentation';
}
