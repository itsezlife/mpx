import 'package:mpx_editor/src/render/steps/cutout_step.dart';
import 'package:mpx_editor/src/render/steps/enhance_step.dart';
import 'package:mpx_editor/src/render/steps/entities_step.dart';
import 'package:mpx_editor/src/render/steps/paint_step.dart';
import 'package:mpx_editor/src/render/steps/regional_blur_step.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';
import 'package:mpx_editor/src/render/steps/sharpen_step.dart';
import 'package:mpx_editor/src/render/steps/skin_step.dart';
import 'package:mpx_editor/src/render/steps/tone_step.dart';

/// The steps a picture is drawn in, the first at the bottom: the order
/// `EditRecipe` documents.
///
/// The list is whole. A tool that is not built yet has its step here already
/// (see [UnbuiltStep]), so building it changes that step's file and nothing
/// else. The geometry has no step: it moves the finished picture and draws
/// nothing (`EditFrame`).
abstract final class RenderSteps {
  /// New steps for one picture.
  static List<RenderStep<Object>> create() => [
    SkinStep(),
    EnhanceStep(),
    SharpenStep(),
    ToneStep(),
    RegionalBlurStep(),
    PaintStep(),
    EntitiesStep(),
    CutoutStep(),
  ];
}
