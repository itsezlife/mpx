import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/edit_notice.dart';
import 'package:mpx_editor/src/shell/edit_slots.dart';
import 'package:mpx_editor/src/video/video.dart';

/// A video's quick controls, for a skin to build
/// (`EditSkin.buildVideoControls`): the engine they work, which of them there
/// are, and what the host adds.
@immutable
final class EditVideoControls {
  /// Creates the controls of [video].
  const EditVideoControls({
    required this.video,
    required this.tools,
    required this.onNotice,
    this.pickCover,
  });

  /// The controls of the video [session] edits; null for a photo, and for a
  /// video with none of these tools. The session is loaded.
  static EditVideoControls? of(
    EditSession session, {
    required ValueChanged<EditNotice> onNotice,
    EditSlots slots = const EditSlots(),
  }) {
    final video = session.video;
    final tools = session.brief.tools.intersection(_all);
    if (video == null || tools.isEmpty) return null;
    return EditVideoControls(
      video: video,
      tools: tools,
      onNotice: onNotice,
      pickCover: switch (slots.pickEntity) {
        final pick? => (context) async => switch (await pick(
          EditContentRequest(
            context: context,
            kind: EditContentKind.photo,
            addPhoto: session.addAsset,
          ),
        )) {
          EntityPick$Photo(:final asset) => asset,
          _ => null,
        },
        null => null,
      },
    );
  }

  static const Set<EditTool> _all = {
    EditTool.trim,
    EditTool.mute,
    EditTool.quality,
    EditTool.cover,
  };

  /// The engine.
  final VideoEditController video;

  /// Which of the trim, the sound, the quality and the cover there are.
  final Set<EditTool> tools;

  /// Asks the host for a photo to be the cover, over the given place; null
  /// where it has none to give.
  final Future<RecipeAssetId?> Function(BuildContext context)? pickCover;

  /// Shows a word to the user, on the surface the controls are on.
  final ValueChanged<EditNotice> onNotice;
}
