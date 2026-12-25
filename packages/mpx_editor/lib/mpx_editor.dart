/// A photo and video editor in layers a host takes one by one.
///
/// Every change is an `EditRecipe` of `mpx_core`, a value over the untouched
/// original. From the bottom up:
///
/// - **surface** and **color**: the sheet and the buttons of the editor's own
///   surfaces, and choosing a colour (palette, picker, eyedropper), for every
///   tool;
/// - **engines** (`crop`, `adjust`, `paint`, `entities`, `cutout`, `video`):
///   one tool each, without widgets, over its own part of the recipe;
/// - **render**: the preview, the still export and the canvas;
/// - **session**: one item's editing with its history;
/// - **shell**: the edit surface (`EditSurface`), configured by data: an
///   `EditScenario` says what the edit is for, an `EditPolicy` how it behaves
///   on the platform, `EditSlots` what the host adds, an `EditSkin` what it
///   looks like;
/// - **skin**: the preset look (`EditorSkin`, in `EditorTokens`,
///   `EditorLabels` and `EditorMotion`) and `MediaEditor.open`, the editor in
///   a route.
///
/// Which tools show is an `EditToolTable` of the scenario, read through what
/// the engines can do (`EditReach`); a host turns tools on and off with
/// `EditPolicyScope` inside that.
library;

// One library per folder, which holds that folder's exports.
export 'src/adjust/adjust.dart';
export 'src/canvas/canvas.dart';
export 'src/color/color.dart';
export 'src/crop/crop.dart';
export 'src/cutout/cutout.dart';
export 'src/entities/entities.dart';
export 'src/paint/paint.dart';
export 'src/policy/policy.dart';
export 'src/render/render.dart';
export 'src/session/session.dart';
export 'src/shell/shell.dart';
export 'src/skin/skin.dart';
export 'src/stroke/stroke.dart';
export 'src/surface/surface.dart';
export 'src/text/text.dart';
export 'src/video/video.dart';
