import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/policy/edit_tool.dart';

/// Which colour changes this version of the package draws, whatever a policy
/// lists: the engine offers nothing outside of it.
abstract final class AdjustReach {
  /// On a photo: everything. Whether skin is offered hangs on a face too
  /// (`AdjustController.hasFace`).
  static const AdjustSupport still = AdjustSupport(
    tools: {...AdjustTool.values},
    tints: true,
    curves: true,
    blur: true,
  );

  /// On a [kind] of source. A video's player may draw less; its effect chain
  /// says so.
  static AdjustSupport of(EditSourceKind kind) => switch (kind) {
    EditSourceKind.photo || EditSourceKind.cover => still,
    EditSourceKind.video || EditSourceKind.animation => AdjustSupport.perPixel,
  };
}
