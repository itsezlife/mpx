import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/crop/crop_frame.dart';
import 'package:mpx_editor/src/policy/edit_reach.dart';
import 'package:mpx_editor/src/policy/edit_tool.dart';
import 'package:mpx_editor/src/policy/edit_tool_table.dart';

/// What an edit is for, as const data: its tools, its crop frame, the file it
/// makes and its limits.
///
/// No code asks which scenario it is given, so a host makes its own with this
/// constructor, or from a shipped one with [copyWith]:
///
/// ```dart
/// final banner = EditScenario.avatarCropOnly.copyWith(
///   name: 'banner',
///   frame: const CropFrame.locked(ratio: 3),
///   output: const OutputSpec(maxSide: 1500),
/// );
/// ```
@immutable
final class EditScenario {
  /// Creates a scenario.
  const EditScenario({
    required this.name,
    required this.tools,
    this.frame = const CropFrame.free(),
    this.output = const OutputSpec(),
    this.hdOutput,
    this.limits = const EditLimits(),
    this.alwaysResult = false,
  });

  /// Media on its way into a message.
  static const EditScenario attach = EditScenario(
    name: 'attach',
    tools: _attachTools,
    output: _messagePhoto,
    hdOutput: OutputSpec(),
  );

  /// Media that takes the place of a sent message's. The tools are
  /// [attach]'s; sending the edit as a new message instead is the host's
  /// action.
  static const EditScenario replace = EditScenario(
    name: 'replace',
    tools: _replaceTools,
    output: _messagePhoto,
    hdOutput: OutputSpec(),
  );

  /// A profile picture or video, with the platform's tools.
  static const EditScenario avatar = EditScenario(
    name: 'avatar',
    tools: _avatarTools,
    frame: _circle,
    output: _avatarPhoto,
    limits: EditLimits(
      maxDuration: Duration(milliseconds: 9600),
      alwaysMuted: true,
      hasAvatarStart: true,
    ),
    alwaysResult: true,
  );

  /// A picture cut to a frame and nothing more, the same on every platform.
  /// The ratio, the shape and the size are the host's to change.
  static const EditScenario avatarCropOnly = EditScenario(
    name: 'avatarCropOnly',
    tools: EditToolTable.everywhere({
      EditSourceKind.photo: EditToolRow(
        on: {EditTool.frame, EditTool.turn, EditTool.mirror},
      ),
    }),
    frame: _circle,
    output: _avatarPhoto,
    alwaysResult: true,
  );

  /// A sticker: one size, transparent, with rounded corners. It is an animation
  /// where something moves over it and the session has an encoder for one.
  static const EditScenario sticker = EditScenario(
    name: 'sticker',
    tools: _stickerTools,
    frame: CropFrame.locked(ratio: 1, shape: CropShape.roundedRect(1 / 8)),
    output: OutputSpec(
      maxSide: 512,
      upscale: true,
      format: StillFormat.webp,
      quality: 100,
      alpha: true,
      clip: OutputClip.roundedRect(1 / 8),
    ),
    limits: EditLimits(
      minDuration: Duration(milliseconds: 800),
      maxDuration: Duration(seconds: 3),
      maxBytes: 255 * 1024,
      photoAnimates: true,
    ),
    alwaysResult: true,
  );

  /// The picture behind a screen; its size is the host's to change.
  static const EditScenario wallpaper = EditScenario(
    name: 'wallpaper',
    tools: _wallpaperTools,
    limits: EditLimits(photoMoves: false),
    alwaysResult: true,
  );

  /// Names the scenario in diagnostics; nothing else reads it.
  final String name;

  /// The tools, per kind of source and platform.
  final EditToolTable tools;

  /// The crop frame.
  final CropFrame frame;

  /// The still the edit makes.
  final OutputSpec output;

  /// The still when the user chose high quality; null where there is no such
  /// choice.
  final OutputSpec? hdOutput;

  /// The bounds of the edit.
  final EditLimits limits;

  /// Whether finishing without a change still makes a result.
  final bool alwaysResult;

  /// The still to make under the user's [settings].
  OutputSpec outputFor(ExportSettings settings) =>
      settings.photoHd ? hdOutput ?? output : output;

  /// This scenario with the given fields replaced.
  EditScenario copyWith({
    String? name,
    EditToolTable? tools,
    CropFrame? frame,
    OutputSpec? output,
    OutputSpec? hdOutput,
    EditLimits? limits,
    bool? alwaysResult,
  }) => EditScenario(
    name: name ?? this.name,
    tools: tools ?? this.tools,
    frame: frame ?? this.frame,
    output: output ?? this.output,
    hdOutput: hdOutput ?? this.hdOutput,
    limits: limits ?? this.limits,
    alwaysResult: alwaysResult ?? this.alwaysResult,
  );

  @override
  bool operator ==(Object other) =>
      other is EditScenario &&
      other.name == name &&
      other.tools == tools &&
      other.frame == frame &&
      other.output == output &&
      other.hdOutput == hdOutput &&
      other.limits == limits &&
      other.alwaysResult == alwaysResult;

  @override
  int get hashCode =>
      Object.hash(name, tools, frame, output, hdOutput, limits, alwaysResult);

  @override
  String toString() => 'EditScenario($name)';
}

/// The bounds a scenario sets on an edit.
@immutable
final class EditLimits {
  /// Creates the limits; without arguments, only [workingSide] holds.
  const EditLimits({
    this.workingSide = 2560,
    this.minDuration = Duration.zero,
    this.maxDuration,
    this.maxBytes,
    this.uploadLimit,
    this.alwaysMuted = false,
    this.hasAvatarStart = false,
    this.photoMoves = true,
    this.photoAnimates = false,
  }) : assert(workingSide > 0, 'workingSide must be positive.');

  /// The longest side a photo is worked on at, in pixels.
  final int workingSide;

  /// The shortest a video may be cut to, and an animation lasts.
  final Duration minDuration;

  /// The longest a video or an animation may be; null when the whole of it may go.
  final Duration? maxDuration;

  /// The largest still or animation the edit may make, in bytes; null without a
  /// bound. It is written smaller, or an animation worse, until it fits.
  final int? maxBytes;

  /// The largest video the host sends, in bytes; null without a bound. A video
  /// that would be larger is not finished, and the user is told.
  final int? uploadLimit;

  /// Whether a video goes without its sound whatever the user chose.
  final bool alwaysMuted;

  /// Whether the play handle chooses the still a video opens on, where there
  /// is no cover to choose apart from it.
  final bool hasAvatarStart;

  /// Whether a photo with something that moves over it may go as a short video;
  /// otherwise it stays a still, and what moves stands.
  final bool photoMoves;

  /// Whether such a photo goes as an animation with transparency instead, where
  /// the session has an encoder for one.
  final bool photoAnimates;

  /// These limits with the given fields replaced: a host adds its
  /// [uploadLimit] to a shipped scenario's.
  EditLimits copyWith({
    int? workingSide,
    Duration? minDuration,
    Duration? maxDuration,
    int? maxBytes,
    int? uploadLimit,
    bool? alwaysMuted,
    bool? hasAvatarStart,
    bool? photoMoves,
    bool? photoAnimates,
  }) => EditLimits(
    workingSide: workingSide ?? this.workingSide,
    minDuration: minDuration ?? this.minDuration,
    maxDuration: maxDuration ?? this.maxDuration,
    maxBytes: maxBytes ?? this.maxBytes,
    uploadLimit: uploadLimit ?? this.uploadLimit,
    alwaysMuted: alwaysMuted ?? this.alwaysMuted,
    hasAvatarStart: hasAvatarStart ?? this.hasAvatarStart,
    photoMoves: photoMoves ?? this.photoMoves,
    photoAnimates: photoAnimates ?? this.photoAnimates,
  );

  @override
  bool operator ==(Object other) =>
      other is EditLimits &&
      other.workingSide == workingSide &&
      other.minDuration == minDuration &&
      other.maxDuration == maxDuration &&
      other.maxBytes == maxBytes &&
      other.uploadLimit == uploadLimit &&
      other.alwaysMuted == alwaysMuted &&
      other.hasAvatarStart == hasAvatarStart &&
      other.photoMoves == photoMoves &&
      other.photoAnimates == photoAnimates;

  @override
  int get hashCode => Object.hash(
    workingSide,
    minDuration,
    maxDuration,
    maxBytes,
    uploadLimit,
    alwaysMuted,
    hasAvatarStart,
    photoMoves,
    photoAnimates,
  );

  @override
  String toString() =>
      'EditLimits($workingSide px, $minDuration to $maxDuration, '
      '$maxBytes bytes, upload: $uploadLimit, alwaysMuted: $alwaysMuted, '
      'hasAvatarStart: $hasAvatarStart)';
}

const CropFrame _circle = CropFrame.locked(
  ratio: 1,
  shape: CropShape.ellipse(),
);
const OutputSpec _messagePhoto = OutputSpec(maxSide: 1280);
const OutputSpec _avatarPhoto = OutputSpec(maxSide: 800);

// --- The tool tables ---

const Set<EditTool> _crop = {
  EditTool.frame,
  EditTool.wheel,
  EditTool.turn,
  EditTool.mirror,
  EditTool.ratios,
};
const Set<EditTool> _colour = {EditTool.adjust, EditTool.blur, EditTool.curves};
const Set<EditTool> _overlays = {
  EditTool.brush,
  EditTool.shapes,
  EditTool.text,
  EditTool.stickers,
};
const Set<EditTool> _videoTools = {
  EditTool.trim,
  EditTool.mute,
  EditTool.quality,
  EditTool.cover,
};

const EditToolTable _attachTools = EditToolTable(
  android: _androidMessage,
  iOS: _iOSMessage,
  desktop: {
    EditSourceKind.photo: _desktopPhoto,
    EditSourceKind.video: _desktopVideo,
    EditSourceKind.cover: _desktopFramed,
  },
  web: _webMessage,
);

// As attach, but a desktop replaces only the cover of a sent video.
const EditToolTable _replaceTools = EditToolTable(
  android: _androidMessage,
  iOS: _iOSMessage,
  desktop: {
    EditSourceKind.photo: _desktopPhoto,
    EditSourceKind.cover: _desktopFramed,
  },
  web: _webMessage,
);

const Map<EditSourceKind, EditToolRow> _androidMessage = {
  EditSourceKind.photo: EditToolRow(
    on: {..._crop, ..._colour, ..._overlays, EditTool.quality},
  ),
  EditSourceKind.video: EditToolRow(
    on: {
      ..._crop,
      EditTool.adjust,
      EditTool.curves,
      ..._overlays,
      ..._videoTools,
    },
  ),
  EditSourceKind.animation: EditToolRow(
    on: {
      ..._crop,
      EditTool.adjust,
      EditTool.curves,
      ..._overlays,
      EditTool.trim,
    },
  ),
};

const Map<EditSourceKind, EditToolRow> _iOSMessage = {
  EditSourceKind.photo: EditToolRow(
    on: {..._crop, ..._colour, ..._overlays, EditTool.quality},
  ),
  EditSourceKind.video: EditToolRow(
    on: {
      EditTool.frame,
      EditTool.turn,
      EditTool.mirror,
      EditTool.ratios,
      ..._colour,
      ..._overlays,
      ..._videoTools,
    },
  ),
  EditSourceKind.animation: EditToolRow(
    on: {
      EditTool.frame,
      EditTool.turn,
      EditTool.mirror,
      EditTool.ratios,
      ..._colour,
      ..._overlays,
    },
  ),
};

const EditToolRow _desktopPhoto = EditToolRow(
  on: {
    EditTool.frame,
    EditTool.turn,
    EditTool.mirror,
    EditTool.ratios,
    ..._overlays,
  },
  off: {EditTool.wheel, ..._colour},
);

// A picture whose ratio is not the user's to choose.
const EditToolRow _desktopFramed = EditToolRow(
  on: {EditTool.frame, EditTool.turn, EditTool.mirror, ..._overlays},
  off: {EditTool.wheel, ..._colour},
);

const EditToolRow _desktopVideo = EditToolRow(
  on: {EditTool.frame, EditTool.turn, EditTool.mirror, ..._videoTools},
  off: {EditTool.brush, EditTool.text, EditTool.stickers, EditTool.adjust},
);

const Map<EditSourceKind, EditToolRow> _webMessage = {
  EditSourceKind.photo: _webPhoto,
  EditSourceKind.video: EditToolRow(
    on: {
      ..._crop,
      EditTool.adjust,
      EditTool.brush,
      EditTool.text,
      EditTool.stickers,
      ..._videoTools,
    },
  ),
};

const EditToolRow _webPhoto = EditToolRow(
  on: {
    ..._crop,
    EditTool.adjust,
    EditTool.brush,
    EditTool.text,
    EditTool.stickers,
  },
  off: {EditTool.blur, EditTool.curves, EditTool.shapes},
);

const Set<EditTool> _webFramedOn = {
  EditTool.frame,
  EditTool.wheel,
  EditTool.turn,
  EditTool.mirror,
  EditTool.adjust,
  EditTool.brush,
  EditTool.text,
  EditTool.stickers,
};

const EditToolTable _avatarTools = EditToolTable(
  android: {
    EditSourceKind.photo: EditToolRow(
      on: {
        EditTool.frame,
        EditTool.turn,
        EditTool.mirror,
        ..._colour,
        ..._overlays,
      },
    ),
    EditSourceKind.video: EditToolRow(
      on: {
        EditTool.frame,
        EditTool.turn,
        EditTool.mirror,
        EditTool.adjust,
        EditTool.curves,
        ..._overlays,
        EditTool.trim,
        EditTool.cover,
      },
    ),
  },
  iOS: {
    EditSourceKind.photo: EditToolRow(
      on: {
        EditTool.frame,
        EditTool.turn,
        EditTool.mirror,
        ..._colour,
        ..._overlays,
      },
    ),
    EditSourceKind.video: EditToolRow(
      on: {
        EditTool.frame,
        EditTool.turn,
        EditTool.mirror,
        EditTool.adjust,
        EditTool.curves,
        ..._overlays,
        EditTool.trim,
      },
    ),
  },
  desktop: {
    EditSourceKind.photo: _desktopFramed,
    EditSourceKind.video: _desktopVideo,
  },
  web: {
    EditSourceKind.photo: EditToolRow(
      on: _webFramedOn,
      off: {EditTool.blur, EditTool.curves, EditTool.shapes},
    ),
    EditSourceKind.video: EditToolRow(on: {EditTool.trim}),
  },
);

const EditToolTable _stickerTools = EditToolTable(
  android: {
    EditSourceKind.photo: EditToolRow(
      on: {EditTool.frame, ..._colour, ..._overlays, EditTool.cutout},
    ),
  },
  iOS: {
    EditSourceKind.photo: EditToolRow(
      on: {
        EditTool.frame,
        EditTool.adjust,
        EditTool.curves,
        ..._overlays,
        EditTool.cutout,
      },
    ),
    EditSourceKind.video: EditToolRow(
      on: {
        EditTool.frame,
        EditTool.adjust,
        EditTool.curves,
        ..._overlays,
        EditTool.trim,
      },
      from: EditStage.animated,
    ),
  },
  desktop: {
    EditSourceKind.photo: EditToolRow(
      on: {EditTool.frame, EditTool.turn, EditTool.mirror, ..._overlays},
      off: {EditTool.wheel, ..._colour, EditTool.cutout},
    ),
    EditSourceKind.video: EditToolRow(
      on: {EditTool.trim},
      from: EditStage.animated,
    ),
  },
  web: {
    EditSourceKind.photo: EditToolRow(
      on: _webFramedOn,
      off: {EditTool.blur, EditTool.curves, EditTool.shapes, EditTool.cutout},
    ),
  },
);

const EditToolTable _wallpaperTools = EditToolTable(
  android: {
    EditSourceKind.photo: EditToolRow(on: {..._crop, ..._colour, ..._overlays}),
  },
  iOS: {
    EditSourceKind.photo: EditToolRow(on: {EditTool.adjust, EditTool.curves}),
  },
  desktop: {EditSourceKind.photo: _desktopPhoto},
  web: {EditSourceKind.photo: _webPhoto},
);
