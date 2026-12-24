import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/crop/crop.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/video/video.dart';

/// What a session is to make of its item: the tools, the frame, the file and
/// the bounds.
///
/// A scenario with its tools resolved for one kind of item on one platform;
/// a host without scenarios writes its own.
@immutable
final class EditBrief {
  /// Creates the brief.
  const EditBrief({
    required this.tools,
    this.frame = const CropFrame.free(),
    this.output = const OutputSpec(),
    this.hdOutput,
    this.maxBytes,
    this.alwaysResult = false,
    this.workingSide = 2560,
    this.videoLimits = const VideoEditLimits(),
    this.photoMoves = true,
    this.photoAnimates = false,
  }) : assert(workingSide > 0, 'workingSide must be positive.'),
       assert(maxBytes == null || maxBytes > 0, 'maxBytes must be positive.');

  /// The tools the user has; no other can be entered.
  final Set<EditTool> tools;

  /// The crop's frame.
  final CropFrame frame;

  /// The still to make.
  final OutputSpec output;

  /// The still to make in high quality; null where there is no such choice.
  final OutputSpec? hdOutput;

  /// The most bytes the still's file may have; null for no limit. See
  /// `EditRender.still` for what gives way.
  final int? maxBytes;

  /// Whether finishing without a change still makes a result.
  final bool alwaysResult;

  /// The longest side in pixels a photo and the frame a video stands on are
  /// shown at while they are edited, and a video's overlay is drawn at.
  final int workingSide;

  /// The bounds of a video, a photo's that becomes one too.
  final VideoEditLimits videoLimits;

  /// Whether a photo with something that moves over it may go as a short
  /// video; otherwise it stays a still, and what moves stands.
  final bool photoMoves;

  /// Whether a photo with something that moves over it goes as an animation
  /// with transparency instead, where the session has an encoder for one; where
  /// it has none [photoMoves] decides. It is as large as [output] says, has no
  /// more than [maxBytes] and lasts as long as [videoLimits] allow.
  final bool photoAnimates;

  /// The still to make under [settings].
  OutputSpec outputFor(ExportSettings settings) =>
      settings.photoHd ? hdOutput ?? output : output;
}
