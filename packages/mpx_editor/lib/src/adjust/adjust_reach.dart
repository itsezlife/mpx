import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/policy/edit_tool.dart';

/// Which colour changes this version of the package draws, whatever a policy
/// lists: the engine offers nothing outside of it.
abstract final class AdjustReach {
  /// On a photo.
  static const AdjustSupport still = AdjustSupport(
    tools: {
      AdjustTool.exposure,
      AdjustTool.contrast,
      AdjustTool.saturation,
      AdjustTool.warmth,
      AdjustTool.fade,
      AdjustTool.highlights,
      AdjustTool.shadows,
      AdjustTool.vignette,
      AdjustTool.grain,
    },
    tints: true,
  );

  /// On a [kind] of source. A video's player may draw less; its effect chain
  /// says so.
  static AdjustSupport of(EditSourceKind kind) => switch (kind) {
    EditSourceKind.photo || EditSourceKind.cover => still,
    EditSourceKind.video || EditSourceKind.animation => AdjustSupport.perPixel,
  };
}
