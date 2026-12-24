import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/adjust/adjust.dart';
import 'package:mpx_editor/src/canvas/canvas.dart';
import 'package:mpx_editor/src/crop/crop.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/paint/paint.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/session/edit_brief.dart';
import 'package:mpx_editor/src/session/edit_files.dart';
import 'package:mpx_editor/src/session/edit_item.dart';
import 'package:mpx_editor/src/session/edit_result.dart';
import 'package:mpx_editor/src/session/edit_session_policy.dart';
import 'package:mpx_editor/src/session/edit_session_state.dart';
import 'package:mpx_editor/src/video/video.dart';

/// One item's editing, without a widget: the edit as it changes, its one
/// history over all tools, the tool the user is in, Done and discard.
final class EditSession implements ValueListenable<EditSessionState> {
  /// Opens [item].
  EditSession({
    required this.item,
    required this.brief,
    required this.files,
    required this.encoder,
    this.saved,
    ExportSettings settings = const ExportSettings(),
    EditSessionPolicy? policy,
    this.content = const RenderContent(),
    this.memory,
    this.textLook = const EntityTextLook(),
    this.suggestedAngle,
  }) : policy = policy ?? EditSessionPolicy.forPlatform();

  final EditItem item;
  final EditBrief brief;
  final EditFiles files;
  final PixelEncoder encoder;
  final Uint8List? saved;
  final EditSessionPolicy policy;
  final RenderContent content;
  final EditorMemory? memory;
  final EntityTextLook textLook;
  final EditAngle? suggestedAngle;

  @override
  EditSessionState get value => throw UnimplementedError();
  @override
  void addListener(VoidCallback listener) => throw UnimplementedError();
  @override
  void removeListener(VoidCallback listener) => throw UnimplementedError();

  Future<EditSessionState> get loaded => throw UnimplementedError();
  Future<EditResult?> get result => throw UnimplementedError();
  ValueListenable<EditRecipe?> get recipe => throw UnimplementedError();
  ValueListenable<ExportSettings> get settings => throw UnimplementedError();
  RestoredRecipe? get restored => throw UnimplementedError();
  EditPreview? get preview => throw UnimplementedError();
  CropController get crop => throw UnimplementedError();
  AdjustController get adjust => throw UnimplementedError();
  PaintController get paint => throw UnimplementedError();
  EntitiesController get entities => throw UnimplementedError();
  VideoEditController? get video => throw UnimplementedError();
  CanvasTool? get canvasTool => throw UnimplementedError();
  bool enter(EditTool tool) => throw UnimplementedError();
  bool acceptTool() => throw UnimplementedError();
  bool cancelTool() => throw UnimplementedError();
  bool undo() => throw UnimplementedError();
  bool redo() => throw UnimplementedError();
  void setPhotoHd({required bool photoHd}) => throw UnimplementedError();
  RecipeAssetId addAsset(Uint8List bytes, {String extension = 'png'}) =>
      throw UnimplementedError();
  bool done() => throw UnimplementedError();
  bool cancelDone() => throw UnimplementedError();
  bool discard() => throw UnimplementedError();
  void dispose() => throw UnimplementedError();
}
