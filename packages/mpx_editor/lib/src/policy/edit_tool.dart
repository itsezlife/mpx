/// The tools of the editor, by the ids a tool policy turns on and off.
///
/// One engine may stand behind several of them: the crop engine behind
/// [frame], [wheel], [turn], [mirror] and [ratios], for one.
enum EditTool {
  /// The crop frame, free or locked.
  frame,

  /// Free rotation.
  wheel,

  /// The quarter turn.
  turn,

  /// The horizontal flip.
  mirror,

  /// The list of aspect ratios.
  ratios,

  /// The colour sliders and tints.
  adjust,

  /// The regional blur.
  blur,

  /// The tone curves.
  curves,

  /// The brushes and the eraser.
  brush,

  /// The shapes.
  shapes,

  /// Text.
  text,

  /// Stickers and emoji, which the host supplies.
  stickers,

  /// The cut of a video in time.
  trim,

  /// A video without its sound.
  mute,

  /// The quality of the result: a video's step, a photo in high quality.
  quality,

  /// A video's cover.
  cover,

  /// The cut-out of an object, with erase, restore and an outline.
  cutout,
}

/// What is being edited, as far as the tool set depends on it.
enum EditSourceKind {
  /// A photo.
  photo,

  /// A video.
  video,

  /// A short silent loop.
  animation,

  /// A picture chosen as the cover of a video.
  cover,
}
