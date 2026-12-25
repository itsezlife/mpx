import 'package:mpx_core/mpx_core.dart';

/// How a [CompressionPreset] applies to a source.
extension CompressionPresetPlan on CompressionPreset {
  /// What compressing [source] at this step produces ([CompressionPlan.of]).
  CompressionPlan planFor(SourceVideo source) =>
      CompressionPlan.of(source, step: this);
}
