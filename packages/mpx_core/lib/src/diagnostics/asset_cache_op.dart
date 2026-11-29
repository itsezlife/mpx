import 'package:mpx_core/src/diagnostics/mpx_event.dart';

/// The operations of an `AssetCacheScope`'s memory, category `assets`: what a
/// device run reads to tell whether the budgets hold a surface's content.
///
/// | Op | Level | Fields | Ids |
/// | --- | --- | --- | --- |
/// | [budgets] | info | `stillBudget`, `animatedBudget` (bytes) | none |
/// | [evicted] | debug | `tier`, `bytes`, `reason` (`budget`, `pressure`, `clear`), `tierBytes` and `budget` after it | the key |
/// | [redecoded] | debug | `tier`, `pixelWidth`, `pixelHeight` | the key |
enum AssetCacheOp implements DiagnosticOp {
  /// The scope's budgets, when it is made and whenever the host sets them.
  budgets,

  /// An entry nobody showed was dropped with a picture worth keeping: by the
  /// budget of its tier, the memory-pressure signal or a host's clear.
  evicted,

  /// An entry was made again for a content and spec the scope had evicted:
  /// a surface asked for pixels the cache had and gave back.
  redecoded;

  @override
  String get category => 'assets';
}
