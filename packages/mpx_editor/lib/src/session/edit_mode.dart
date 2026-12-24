import 'package:mpx_editor/src/policy/policy.dart';

/// What the user is inside of, with one Cancel and one Done: the tools that
/// share a screen.
///
/// Going from one [EditTool] to another of the same mode keeps the place its
/// Cancel goes back to; a tool of another mode sets a new one.
enum EditMode {
  /// The frame, the wheel, the turn, the flip and the ratios.
  crop,

  /// The sliders, the tints, the regional blur and the curves.
  colour,

  /// The brushes, the shapes, the texts and the host's stickers.
  draw,

  /// The cut-out of an object.
  cutout,

  /// The trim, the sound and the cover of a video.
  video;

  /// The mode [tool] is in; null for the quality, which is a setting beside
  /// the edit and has nothing to cancel.
  static EditMode? of(EditTool tool) => switch (tool) {
    EditTool.frame ||
    EditTool.wheel ||
    EditTool.turn ||
    EditTool.mirror ||
    EditTool.ratios => crop,
    EditTool.adjust || EditTool.blur || EditTool.curves => colour,
    EditTool.brush ||
    EditTool.shapes ||
    EditTool.text ||
    EditTool.stickers => draw,
    EditTool.cutout => cutout,
    EditTool.trim || EditTool.mute || EditTool.cover => video,
    EditTool.quality => null,
  };
}
