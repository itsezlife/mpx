import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/shell/edit_popups.dart';
import 'package:mpx_editor/src/shell/edit_surface_controller.dart';
import 'package:mpx_editor/src/shell/edit_text_panel.dart';

/// What the host puts into the surface: its own bars around the picture, its
/// content to lay over it, its face detector, and its say before changes are
/// dropped.
@immutable
final class EditSlots {
  /// Creates the slots; each may be left out.
  const EditSlots({
    this.top,
    this.bottom,
    this.hasOwnEnd = false,
    this.pickEntity,
    this.paste,
    this.textPanel,
    this.hasFace,
    this.segmenter,
    this.confirmDiscard,
  });

  /// At the top: a way back, a title, actions. Outside of the tools only.
  final EditSlot? top;

  /// Above the row of tools: a caption, a counter. Outside of the tools only;
  /// the keyboard lifts it.
  final EditSlot? bottom;

  /// Whether the host's own bars have the buttons that close and finish the
  /// edit (`EditSurfaceController.close` and `done`), so the row of tools
  /// leaves them out.
  final bool hasOwnEnd;

  /// Asks the user for content of the host's; null when there is none to give,
  /// and then the skin offers none.
  final Future<EntityPick?> Function(EditContentRequest request)? pickEntity;

  /// Gives what there is to paste, for the keys of `EditShortcut.paste`: a
  /// photo or a sticker from the clipboard; null when there is nothing for a
  /// picture. The host reads the clipboard, the editor never does. Without it
  /// the keys are not heard.
  final Future<EntityPick?> Function(EditPasteRequest request)? paste;

  /// The host's emoji for a text. Without one the skin has no button for them,
  /// and a text has the letters of the keyboard only.
  final EditTextPanel? textPanel;

  /// Whether a face is on the untouched photo. Asked once, when the photo is
  /// open; the answer may come late. Without a detector, or when it fails, the
  /// tool that softens skin is not offered.
  final Future<bool> Function(EditSource photo)? hasFace;

  /// Finds the objects of a photo that can be cut out. It looks at the photo
  /// once it is open, where the scenario has the cutout. Without one, or on a
  /// device it has no model for, the user cuts by hand. The host's to dispose,
  /// after the surface.
  final SubjectSegmenter? segmenter;

  /// Asks the user whether to drop changes, in place of the skin's own
  /// prompt; true drops them. The context is a place inside the surface: a
  /// dialog shown from it is over the editor.
  final Future<bool> Function(BuildContext context, EditDiscardReason reason)?
  confirmDiscard;
}

/// One bar of the host's.
@immutable
final class EditSlot {
  /// Creates the bar.
  const EditSlot({required this.extent, required this.builder});

  /// Its height at rest without the safe area, which the surface adds: a frame
  /// that is always on the picture keeps clear of it. It may get taller, as a
  /// caption does, and then lies over the picture.
  final double extent;

  /// Builds it, as wide as the surface. The controller says what is edited.
  final Widget Function(BuildContext context, EditSurfaceController surface)
  builder;
}

/// The kinds of content a host is asked for.
enum EditContentKind {
  /// A sticker.
  sticker,

  /// An emoji.
  emoji,

  /// A photo.
  photo,
}

/// The surface asks the host for content.
@immutable
final class EditContentRequest {
  /// Creates the request.
  const EditContentRequest({
    required this.context,
    required this.kind,
    required this.addPhoto,
    this.anchor,
  });

  /// A place inside the surface: a route or a sheet pushed from it is over the
  /// editor.
  final BuildContext context;

  /// What is asked for.
  final EditContentKind kind;

  /// Where the button that asks is, on the screen: a panel of the host's opens
  /// beside it. Null when no button asked.
  final Rect? anchor;

  /// Takes the bytes of an encoded photo and gives the name to answer with, in
  /// `EntityPick.photo`.
  final RecipeAssetId Function(Uint8List bytes, {String extension}) addPhoto;
}

/// The surface asks the host for what is on the clipboard.
@immutable
final class EditPasteRequest {
  /// Creates the request.
  const EditPasteRequest({required this.context, required this.addPhoto});

  /// A place inside the surface; null when it is not shown.
  final BuildContext? context;

  /// Takes the bytes of an encoded photo and gives the name to answer with, in
  /// `EntityPick.photo`.
  final RecipeAssetId Function(Uint8List bytes, {String extension}) addPhoto;
}
