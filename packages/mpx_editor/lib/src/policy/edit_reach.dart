import 'package:mpx_editor/src/policy/edit_environment.dart';
import 'package:mpx_editor/src/policy/edit_tool.dart';

/// The steps in which the engines learn to edit. Each holds the ones before
/// it.
enum EditStage {
  /// Photos.
  photo,

  /// Videos: cut, crop, quality, cover, and still pictures laid over them.
  video,

  /// Colour on videos.
  videoColour,

  /// A video made into an animated sticker.
  animated;

  /// The stage this version of the package has reached.
  static const EditStage landed = videoColour;

  /// Whether what comes with this stage works once [landed] is reached.
  bool isIn(EditStage landed) => index <= landed.index;
}

/// The tools the engines can offer on each platform, whatever a scenario
/// names. Whether content moves in a result is `MotionPolicy`'s to say.
///
/// A scenario's rows are read through it, so no scenario, a host's own
/// included, offers a tool that would not work.
abstract final class EditReach {
  /// The stage that brings [tool] to a [kind] of source on [platform]; null
  /// where no stage does.
  static EditStage? stageOf(
    EditTool tool,
    EditPlatform platform,
    EditSourceKind kind,
  ) => switch (kind) {
    EditSourceKind.photo || EditSourceKind.cover => _onStill(tool),
    EditSourceKind.video ||
    EditSourceKind.animation => _onVideo(tool, platform),
  };

  static EditStage? _onStill(EditTool tool) => switch (tool) {
    EditTool.trim || EditTool.mute || EditTool.cover => null,
    EditTool.frame ||
    EditTool.wheel ||
    EditTool.turn ||
    EditTool.mirror ||
    EditTool.ratios ||
    EditTool.adjust ||
    EditTool.blur ||
    EditTool.curves ||
    EditTool.brush ||
    EditTool.shapes ||
    EditTool.text ||
    EditTool.stickers ||
    EditTool.quality ||
    EditTool.cutout => EditStage.photo,
  };

  static EditStage? _onVideo(EditTool tool, EditPlatform platform) {
    if (!_editsVideo(platform)) return null;
    return switch (tool) {
      // A free angle is drawn by one platform's video chain only.
      EditTool.wheel =>
        platform == EditPlatform.android ? EditStage.video : null,
      // A second pass over every frame, and a mask: photos only.
      EditTool.blur || EditTool.cutout => null,
      EditTool.adjust || EditTool.curves => EditStage.videoColour,
      EditTool.frame ||
      EditTool.turn ||
      EditTool.mirror ||
      EditTool.ratios ||
      EditTool.brush ||
      EditTool.shapes ||
      EditTool.text ||
      EditTool.stickers ||
      EditTool.trim ||
      EditTool.mute ||
      EditTool.quality ||
      EditTool.cover => EditStage.video,
    };
  }

  static bool _editsVideo(EditPlatform platform) => switch (platform) {
    EditPlatform.android || EditPlatform.iOS || EditPlatform.macOS => true,
    EditPlatform.desktop || EditPlatform.web => false,
  };
}
