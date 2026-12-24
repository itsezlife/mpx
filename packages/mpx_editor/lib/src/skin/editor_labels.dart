import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/policy/edit_tool.dart';

/// The words of the editor, shown and read by screen readers; the host's own
/// in its language.
@immutable
final class EditorLabels {
  /// Creates labels; the defaults are English.
  const EditorLabels({
    this.done = 'Done',
    this.cancel = 'Cancel',
    this.reset = 'Reset',
    this.undo = 'Undo',
    this.redo = 'Redo',
    this.discardTitle = 'Discard changes',
    this.discardText = 'Are you sure you want to discard all changes?',
    this.discard = 'Discard',
    this.notOpened = 'This item cannot be opened',
    this.notRestored = 'The earlier edit could not be opened',
    this.notFinished = 'Could not finish the edit',
    this.videoTooLarge = 'The video is too large to send',
    this.paintFull = 'There is no room for more drawing',
    this.photoHd = 'HD',
    this.frame = 'Crop',
    this.wheel = 'Straighten',
    this.turn = 'Rotate',
    this.mirror = 'Mirror',
    this.ratios = 'Aspect ratio',
    this.ratioFree = 'Free',
    this.ratioOriginal = 'Original',
    this.ratioSquare = 'Square',
    this.adjust = 'Adjust',
    this.tints = 'Tints',
    this.blur = 'Blur',
    this.curves = 'Curves',
    this.brush = 'Draw',
    this.shapes = 'Shapes',
    this.text = 'Text',
    this.stickers = 'Stickers',
    this.allColours = 'All colours',
    this.trim = 'Trim',
    this.mute = 'Mute',
    this.quality = 'Quality',
    this.cover = 'Cover',
    this.cutout = 'Cut out',
  });

  // --- The bars ---

  /// Accepts the tool's changes, or the whole edit.
  final String done;

  /// Leaves the tool or the editor; in the discard prompt, stays.
  final String cancel;

  /// Puts the tool back to where it changes nothing.
  final String reset;

  /// Takes the last step back.
  final String undo;

  /// Makes the last step taken back again.
  final String redo;

  // --- The discard prompt ---

  /// The prompt's title.
  final String discardTitle;

  /// The prompt's question.
  final String discardText;

  /// The prompt's button that drops the changes.
  final String discard;

  // --- Notices ---

  /// Over an item that could not be opened.
  final String notOpened;

  /// The saved edit was left out.
  final String notRestored;

  /// Finishing failed, and the edit is still there.
  final String notFinished;

  /// The video is over the host's limit even at the smallest quality.
  final String videoTooLarge;

  /// The most strokes and shapes are there.
  final String paintFull;

  // --- Settings beside the edit ---

  /// Sends the photo in high quality.
  final String photoHd;

  // --- Crop ---

  /// [EditTool.frame].
  final String frame;

  /// [EditTool.wheel].
  final String wheel;

  /// [EditTool.turn].
  final String turn;

  /// [EditTool.mirror].
  final String mirror;

  /// [EditTool.ratios].
  final String ratios;

  /// The choice of no ratio.
  final String ratioFree;

  /// The picture's own ratio.
  final String ratioOriginal;

  /// The ratio 1:1.
  final String ratioSquare;

  // --- Colour ---

  /// [EditTool.adjust].
  final String adjust;

  /// The colours for the dark and the light areas, where they have a tab.
  final String tints;

  /// [EditTool.blur].
  final String blur;

  /// [EditTool.curves].
  final String curves;

  // --- Paint and entities ---

  /// [EditTool.brush].
  final String brush;

  /// [EditTool.shapes].
  final String shapes;

  /// [EditTool.text].
  final String text;

  /// [EditTool.stickers].
  final String stickers;

  /// Opens the picker with every colour.
  final String allColours;

  // --- Video ---

  /// [EditTool.trim].
  final String trim;

  /// [EditTool.mute].
  final String mute;

  /// [EditTool.quality].
  final String quality;

  /// [EditTool.cover].
  final String cover;

  // --- Cutout ---

  /// [EditTool.cutout].
  final String cutout;

  /// The name of [tool].
  String nameOf(EditTool tool) => switch (tool) {
    EditTool.frame => frame,
    EditTool.wheel => wheel,
    EditTool.turn => turn,
    EditTool.mirror => mirror,
    EditTool.ratios => ratios,
    EditTool.adjust => adjust,
    EditTool.blur => blur,
    EditTool.curves => curves,
    EditTool.brush => brush,
    EditTool.shapes => shapes,
    EditTool.text => text,
    EditTool.stickers => stickers,
    EditTool.trim => trim,
    EditTool.mute => mute,
    EditTool.quality => quality,
    EditTool.cover => cover,
    EditTool.cutout => cutout,
  };
}
