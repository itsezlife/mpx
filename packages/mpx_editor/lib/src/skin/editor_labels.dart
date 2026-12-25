import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/crop/crop.dart';
import 'package:mpx_editor/src/policy/edit_tool.dart';
import 'package:mpx_editor/src/video/video.dart';

/// The words of the editor, shown and read by screen readers; the host's own
/// in its language.
@immutable
final class EditorLabels {
  /// Creates labels; the defaults are English.
  const EditorLabels({
    this.done = 'Done',
    this.cancel = 'Cancel',
    this.reset = 'Reset',
    this.auto = 'Auto',
    this.undo = 'Undo',
    this.redo = 'Redo',
    this.discardTitle = 'Discard changes',
    this.discardText = 'Are you sure you want to discard all changes?',
    this.discard = 'Discard',
    this.notOpened = 'This item cannot be opened',
    this.notEncodable = 'This device cannot edit this video',
    this.notRestored = 'The earlier edit could not be opened',
    this.notFinished = 'Could not finish the edit',
    this.videoTooLarge = 'The video is too large to send',
    this.motionStill = 'Animated items will not move here',
    this.motionReordered = 'Some items changed their order',
    this.paintFull = 'There is no room for more drawing',
    this.photoQuality = 'High quality',
    this.photoHd = 'HD',
    this.photoSd = 'SD',
    this.frame = 'Crop',
    this.wheel = 'Straighten',
    this.turn = 'Rotate',
    this.mirror = 'Mirror',
    this.ratios = 'Aspect ratio',
    this.ratioFree = 'Free',
    this.ratioOriginal = 'Original',
    this.ratioSquare = 'Square',
    this.corners = 'Corners',
    this.cornersHint = 'Choose how rounded the corners should look.',
    this.cornersLarge = 'Large',
    this.cornersMedium = 'Medium',
    this.cornersSmall = 'Small',
    this.cornersNone = 'None',
    this.adjust = 'Adjust',
    this.tints = 'Tints',
    this.blur = 'Blur',
    this.curves = 'Curves',
    this.skin = 'Soften skin',
    this.enhance = 'Enhance',
    this.exposure = 'Exposure',
    this.contrast = 'Contrast',
    this.saturation = 'Saturation',
    this.warmth = 'Warmth',
    this.fade = 'Fade',
    this.highlights = 'Highlights',
    this.shadows = 'Shadows',
    this.vignette = 'Vignette',
    this.grain = 'Grain',
    this.sharpen = 'Sharpen',
    this.brightness = 'Brightness',
    this.tintShadows = 'Shadows',
    this.tintHighlights = 'Highlights',
    this.intensity = 'Intensity',
    this.none = 'None',
    this.blurOff = 'Off',
    this.blurRadial = 'Radial',
    this.blurLinear = 'Linear',
    this.curveAll = 'All',
    this.curveRed = 'Red',
    this.curveGreen = 'Green',
    this.curveBlue = 'Blue',
    this.brush = 'Draw',
    this.shapes = 'Shapes',
    this.text = 'Text',
    this.stickers = 'Stickers',
    this.allColours = 'All colours',
    this.trim = 'Trim',
    this.mute = 'Mute',
    this.quality = 'Quality',
    this.cover = 'Cover',
    this.muted = 'The video goes without sound',
    this.unmuted = 'The video goes with its sound',
    this.qualityFixed = 'The video is too small for another quality',
    this.qualityLow = 'Low',
    this.qualityHigh = 'High',
    this.setCover = 'Set cover',
    this.coverFromPhotos = 'From photos',
    this.trimStart = 'Start',
    this.trimEnd = 'End',
    this.position = 'Position',
    this.play = 'Play',
    this.pause = 'Pause',
    this.qualityWhole = 'Original',
    this.describeVideo = videoLine,
    this.cutout = 'Cut out',
    this.cutoutHint = 'Tap an object to cut it out',
    this.undoCut = 'Undo cut',
    this.erase = 'Erase',
    this.restore = 'Restore',
    this.outline = 'Outline',
    this.brushSize = 'Size',
    this.notCutOut = 'Could not cut this out',
  });

  // --- The bars ---

  /// Accepts the tool's changes, or the whole edit.
  final String done;

  /// Leaves the tool or the editor; in the discard prompt, stays.
  final String cancel;

  /// Puts the tool back to where it changes nothing.
  final String reset;

  /// Turns an untouched crop to the angle that levels it.
  final String auto;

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

  /// A video this device cannot make another one of.
  final String notEncodable;

  /// The word for an item that was not opened because of [error].
  String notOpenedFor(Object error) => switch (error) {
    VideoNotEncodable() => notEncodable,
    _ => notOpened,
  };

  /// The saved edit was left out.
  final String notRestored;

  /// Finishing failed, and the edit is still there.
  final String notFinished;

  /// The video is over the host's limit even at the smallest quality.
  final String videoTooLarge;

  /// What moved in the editor stands still in what was made.
  final String motionStill;

  /// Something between two items that move is now under or over both.
  final String motionReordered;

  /// The most strokes and shapes are there.
  final String paintFull;

  // --- Settings beside the edit ---

  /// Whether the photo is sent in high quality, for screen readers.
  final String photoQuality;

  /// On the button of [photoQuality] while it is on: two or three letters.
  final String photoHd;

  /// And while it is off.
  final String photoSd;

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

  /// The choice of the corners a picture is cut to.
  final String corners;

  /// What the choice of the [corners] is for, over it.
  final String cornersHint;

  /// The roundest of the [corners], from a quarter of the shorter side.
  final String cornersLarge;

  /// Those from a sixth.
  final String cornersMedium;

  /// Any smaller.
  final String cornersSmall;

  /// Square ones.
  final String cornersNone;

  // --- Colour ---

  /// [EditTool.adjust].
  final String adjust;

  /// The colours for the dark and the light areas, where they have a tab.
  final String tints;

  /// [EditTool.blur].
  final String blur;

  /// [EditTool.curves].
  final String curves;

  /// [AdjustTool.skin].
  final String skin;

  /// [AdjustTool.enhance].
  final String enhance;

  /// [AdjustTool.exposure].
  final String exposure;

  /// [AdjustTool.contrast].
  final String contrast;

  /// [AdjustTool.saturation].
  final String saturation;

  /// [AdjustTool.warmth].
  final String warmth;

  /// [AdjustTool.fade].
  final String fade;

  /// [AdjustTool.highlights].
  final String highlights;

  /// [AdjustTool.shadows].
  final String shadows;

  /// [AdjustTool.vignette].
  final String vignette;

  /// [AdjustTool.grain].
  final String grain;

  /// [AdjustTool.sharpen].
  final String sharpen;

  /// [AdjustTool.exposure] in a browser, where it is known by this name.
  final String brightness;

  /// The colours for the dark areas.
  final String tintShadows;

  /// The colours for the light areas.
  final String tintHighlights;

  /// How strong a tint or the blur is.
  final String intensity;

  /// No tint.
  final String none;

  /// No blur.
  final String blurOff;

  /// A blur around a circle.
  final String blurRadial;

  /// A blur beside a band.
  final String blurLinear;

  /// The curve of all colours at once.
  final String curveAll;

  /// The curve of red.
  final String curveRed;

  /// The curve of green.
  final String curveGreen;

  /// The curve of blue.
  final String curveBlue;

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

  /// A word when the sound was turned off.
  final String muted;

  /// And when it was turned on again.
  final String unmuted;

  /// The quality of this video cannot be chosen.
  final String qualityFixed;

  /// Over the end of the quality steps with the smallest file.
  final String qualityLow;

  /// And over the other end.
  final String qualityHigh;

  /// Takes the frame that is shown for the cover.
  final String setCover;

  /// Asks for a photo to be the cover.
  final String coverFromPhotos;

  /// The handle that cuts the beginning off, for screen readers.
  final String trimStart;

  /// The handle that cuts the end off.
  final String trimEnd;

  /// The handle that plays.
  final String position;

  /// A click on the picture of a video that stands.
  final String play;

  /// A click on the picture of a video that plays.
  final String pause;

  /// The quality step that leaves a video as large as it is; the others are
  /// their height, as `720p`.
  final String qualityWhole;

  /// What will be sent, in a line.
  final String Function(VideoOutput output) describeVideo;

  /// The size, the length and about how many bytes: `1280x720, 0:08, ~2.3 MB`.
  static String videoLine(VideoOutput output) {
    final MediaDimensions(:width, :height) = output.compression.size;
    return [
      '${width}x$height',
      timeOf(output.duration),
      if (output.estimatedBytes case final bytes?) '~${bytesOf(bytes)}',
    ].join(', ');
  }

  /// [time] as `0:08` or `1:02:03`.
  static String timeOf(Duration time) {
    String two(int value) => '$value'.padLeft(2, '0');
    final seconds = two(time.inSeconds % 60);
    return time.inHours > 0
        ? '${time.inHours}:${two(time.inMinutes % 60)}:$seconds'
        : '${time.inMinutes}:$seconds';
  }

  /// [time] with its tenths, as `0:08.4`: for what is cut to less than a
  /// second.
  static String exactTimeOf(Duration time) =>
      '${timeOf(time)}.${time.inMilliseconds ~/ 100 % 10}';

  /// [bytes] in KB, MB or GB with one decimal, in steps of 1024.
  static String bytesOf(int bytes) {
    var value = bytes / 1024;
    var unit = 0;
    for (; value >= 1024 && unit < 2; unit++) {
      value /= 1024;
    }
    return '${value.toStringAsFixed(1)} ${const ['KB', 'MB', 'GB'][unit]}';
  }

  // --- Cutout ---

  /// [EditTool.cutout].
  final String cutout;

  /// While the objects can be tapped.
  final String cutoutHint;

  /// Brings the whole picture back.
  final String undoCut;

  /// Takes from the picture with a finger.
  final String erase;

  /// Brings back with a finger what was taken.
  final String restore;

  /// The white line around what was cut out, and its width.
  final String outline;

  /// The width of the finger that erases or restores.
  final String brushSize;

  /// The object that was tapped could not be cut out.
  final String notCutOut;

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

  /// The name of the slider of [tool].
  String nameOfAdjust(AdjustTool tool) => switch (tool) {
    AdjustTool.skin => skin,
    AdjustTool.enhance => enhance,
    AdjustTool.exposure => exposure,
    AdjustTool.contrast => contrast,
    AdjustTool.saturation => saturation,
    AdjustTool.warmth => warmth,
    AdjustTool.fade => fade,
    AdjustTool.highlights => highlights,
    AdjustTool.shadows => shadows,
    AdjustTool.vignette => vignette,
    AdjustTool.grain => grain,
    AdjustTool.sharpen => sharpen,
  };

  /// The name of the tint of [range].
  String nameOfTint(AdjustTintRange range) => switch (range) {
    AdjustTintRange.shadows => tintShadows,
    AdjustTintRange.highlights => tintHighlights,
  };

  /// The name of a blur of [shape], or of none.
  String nameOfBlur(RegionalBlurShape? shape) => switch (shape) {
    null => blurOff,
    RegionalBlurShape.radial => blurRadial,
    RegionalBlurShape.linear => blurLinear,
  };

  /// The name of the curve of [channel].
  String nameOfCurve(CurveChannel channel) => switch (channel) {
    CurveChannel.all => curveAll,
    CurveChannel.red => curveRed,
    CurveChannel.green => curveGreen,
    CurveChannel.blue => curveBlue,
  };

  /// The name of [ratio].
  String nameOfRatio(CropRatio ratio) => switch (ratio) {
    CropRatio$Free() => ratioFree,
    CropRatio$Original() => ratioOriginal,
    CropRatio$Of(width: 1, height: 1) => ratioSquare,
    CropRatio$Of(:final width, :final height) => '$width:$height',
  };

  /// The name of corners of [radius], a fraction of the shorter side.
  String nameOfCorners(double radius) => switch (radius) {
    0 => cornersNone,
    < 1 / 6 => cornersSmall,
    < 1 / 4 => cornersMedium,
    _ => cornersLarge,
  };

  /// These words with the given fields replaced.
  EditorLabels copyWith({
    String? done,
    String? cancel,
    String? reset,
    String? auto,
    String? undo,
    String? redo,
    String? discardTitle,
    String? discardText,
    String? discard,
    String? notOpened,
    String? notEncodable,
    String? notRestored,
    String? notFinished,
    String? videoTooLarge,
    String? motionStill,
    String? motionReordered,
    String? paintFull,
    String? photoQuality,
    String? photoHd,
    String? photoSd,
    String? frame,
    String? wheel,
    String? turn,
    String? mirror,
    String? ratios,
    String? ratioFree,
    String? ratioOriginal,
    String? ratioSquare,
    String? corners,
    String? cornersHint,
    String? cornersLarge,
    String? cornersMedium,
    String? cornersSmall,
    String? cornersNone,
    String? adjust,
    String? tints,
    String? blur,
    String? curves,
    String? skin,
    String? enhance,
    String? exposure,
    String? contrast,
    String? saturation,
    String? warmth,
    String? fade,
    String? highlights,
    String? shadows,
    String? vignette,
    String? grain,
    String? sharpen,
    String? brightness,
    String? tintShadows,
    String? tintHighlights,
    String? intensity,
    String? none,
    String? blurOff,
    String? blurRadial,
    String? blurLinear,
    String? curveAll,
    String? curveRed,
    String? curveGreen,
    String? curveBlue,
    String? brush,
    String? shapes,
    String? text,
    String? stickers,
    String? allColours,
    String? trim,
    String? mute,
    String? quality,
    String? cover,
    String? muted,
    String? unmuted,
    String? qualityFixed,
    String? qualityLow,
    String? qualityHigh,
    String? setCover,
    String? coverFromPhotos,
    String? trimStart,
    String? trimEnd,
    String? position,
    String? play,
    String? pause,
    String? qualityWhole,
    String Function(VideoOutput output)? describeVideo,
    String? cutout,
    String? cutoutHint,
    String? undoCut,
    String? erase,
    String? restore,
    String? outline,
    String? brushSize,
    String? notCutOut,
  }) => EditorLabels(
    done: done ?? this.done,
    cancel: cancel ?? this.cancel,
    reset: reset ?? this.reset,
    auto: auto ?? this.auto,
    undo: undo ?? this.undo,
    redo: redo ?? this.redo,
    discardTitle: discardTitle ?? this.discardTitle,
    discardText: discardText ?? this.discardText,
    discard: discard ?? this.discard,
    notOpened: notOpened ?? this.notOpened,
    notEncodable: notEncodable ?? this.notEncodable,
    notRestored: notRestored ?? this.notRestored,
    notFinished: notFinished ?? this.notFinished,
    videoTooLarge: videoTooLarge ?? this.videoTooLarge,
    motionStill: motionStill ?? this.motionStill,
    motionReordered: motionReordered ?? this.motionReordered,
    paintFull: paintFull ?? this.paintFull,
    photoQuality: photoQuality ?? this.photoQuality,
    photoHd: photoHd ?? this.photoHd,
    photoSd: photoSd ?? this.photoSd,
    frame: frame ?? this.frame,
    wheel: wheel ?? this.wheel,
    turn: turn ?? this.turn,
    mirror: mirror ?? this.mirror,
    ratios: ratios ?? this.ratios,
    ratioFree: ratioFree ?? this.ratioFree,
    ratioOriginal: ratioOriginal ?? this.ratioOriginal,
    ratioSquare: ratioSquare ?? this.ratioSquare,
    corners: corners ?? this.corners,
    cornersHint: cornersHint ?? this.cornersHint,
    cornersLarge: cornersLarge ?? this.cornersLarge,
    cornersMedium: cornersMedium ?? this.cornersMedium,
    cornersSmall: cornersSmall ?? this.cornersSmall,
    cornersNone: cornersNone ?? this.cornersNone,
    adjust: adjust ?? this.adjust,
    tints: tints ?? this.tints,
    blur: blur ?? this.blur,
    curves: curves ?? this.curves,
    skin: skin ?? this.skin,
    enhance: enhance ?? this.enhance,
    exposure: exposure ?? this.exposure,
    contrast: contrast ?? this.contrast,
    saturation: saturation ?? this.saturation,
    warmth: warmth ?? this.warmth,
    fade: fade ?? this.fade,
    highlights: highlights ?? this.highlights,
    shadows: shadows ?? this.shadows,
    vignette: vignette ?? this.vignette,
    grain: grain ?? this.grain,
    sharpen: sharpen ?? this.sharpen,
    brightness: brightness ?? this.brightness,
    tintShadows: tintShadows ?? this.tintShadows,
    tintHighlights: tintHighlights ?? this.tintHighlights,
    intensity: intensity ?? this.intensity,
    none: none ?? this.none,
    blurOff: blurOff ?? this.blurOff,
    blurRadial: blurRadial ?? this.blurRadial,
    blurLinear: blurLinear ?? this.blurLinear,
    curveAll: curveAll ?? this.curveAll,
    curveRed: curveRed ?? this.curveRed,
    curveGreen: curveGreen ?? this.curveGreen,
    curveBlue: curveBlue ?? this.curveBlue,
    brush: brush ?? this.brush,
    shapes: shapes ?? this.shapes,
    text: text ?? this.text,
    stickers: stickers ?? this.stickers,
    allColours: allColours ?? this.allColours,
    trim: trim ?? this.trim,
    mute: mute ?? this.mute,
    quality: quality ?? this.quality,
    cover: cover ?? this.cover,
    muted: muted ?? this.muted,
    unmuted: unmuted ?? this.unmuted,
    qualityFixed: qualityFixed ?? this.qualityFixed,
    qualityLow: qualityLow ?? this.qualityLow,
    qualityHigh: qualityHigh ?? this.qualityHigh,
    setCover: setCover ?? this.setCover,
    coverFromPhotos: coverFromPhotos ?? this.coverFromPhotos,
    trimStart: trimStart ?? this.trimStart,
    trimEnd: trimEnd ?? this.trimEnd,
    position: position ?? this.position,
    play: play ?? this.play,
    pause: pause ?? this.pause,
    qualityWhole: qualityWhole ?? this.qualityWhole,
    describeVideo: describeVideo ?? this.describeVideo,
    cutout: cutout ?? this.cutout,
    cutoutHint: cutoutHint ?? this.cutoutHint,
    undoCut: undoCut ?? this.undoCut,
    erase: erase ?? this.erase,
    restore: restore ?? this.restore,
    outline: outline ?? this.outline,
    brushSize: brushSize ?? this.brushSize,
    notCutOut: notCutOut ?? this.notCutOut,
  );
}
