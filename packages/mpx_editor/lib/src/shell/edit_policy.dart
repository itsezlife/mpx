import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/color/color.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';
import 'package:mpx_editor/src/policy/edit_tool.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/edit_scenario.dart';
import 'package:mpx_editor/src/shell/edit_shortcut.dart';
import 'package:mpx_editor/src/shell/edit_typing_policy.dart';
import 'package:mpx_editor/src/video/video.dart';

/// Where the user is offered undo and redo. The history is one either way.
enum EditUndoScope {
  /// Inside the paint tool, for its own steps.
  paint,

  /// Everywhere, for every step.
  everywhere,
}

/// How the full editor behaves: where undo shows, when it asks before
/// dropping changes, what it rests in, which keys it hears, and the tools a
/// host turned on or off.
///
/// | | [$Android] | [$IOS] | [$Desktop] | [$Web] |
/// | --- | --- | --- | --- | --- |
/// | Undo and redo | in paint | in paint | in paint | everywhere |
/// | Asks when a changed tool is cancelled | colour, paint, text, stickers | no | no | no |
/// | Asks when a changed editor is closed | no | yes | no | yes |
/// | Rests in the crop | no | no | yes | no |
/// | Keys | standard | standard | desktop | standard |
/// | One tap away | presets, the last ones made | the same | ten colours | as Android |
/// | All colours can be cancelled | no | no | yes | no |
/// | Back while a text is typed | keeps it | keeps it | drops it | drops it |
///
/// Only behaviour differs between them: what it looks like, and how the parts
/// lie, is the skin's. An engine's own rules (gestures,
/// limits, haptics) are in that engine's policy, chosen by the same
/// [environment].
@immutable
final class EditPolicy {
  /// Creates a policy.
  const EditPolicy({
    required this.environment,
    required this.undo,
    required this.asksOnToolCancel,
    required this.asksOnClose,
    this.restsInCrop = false,
    this.shortcuts = EditShortcut.standard,
    this.colours = ColorPalette.standardPresets,
    this.recentColours = ColorPalette.standardRecents,
    this.cancelsColours = false,
    this.typing = EditTypingPolicy.$Phone,
    this.turnedOn = const {},
    this.turnedOff = const {},
    this.video,
    this.entities,
  });

  /// Android's behaviour.
  static const EditPolicy $Android = EditPolicy(
    environment: EditEnvironment(
      platform: EditPlatform.android,
      width: EditWidthClass.narrow,
      input: EditInputClass.touch,
    ),
    undo: EditUndoScope.paint,
    asksOnToolCancel: {
      EditTool.adjust,
      EditTool.blur,
      EditTool.curves,
      EditTool.brush,
      EditTool.shapes,
      EditTool.text,
      EditTool.stickers,
    },
    asksOnClose: false,
  );

  /// iOS's behaviour.
  static const EditPolicy $IOS = EditPolicy(
    environment: EditEnvironment(
      platform: EditPlatform.iOS,
      width: EditWidthClass.narrow,
      input: EditInputClass.touch,
    ),
    undo: EditUndoScope.paint,
    asksOnToolCancel: {},
    asksOnClose: true,
    typing: EditTypingPolicy.$IOS,
  );

  /// The behaviour of macOS, Windows and Linux.
  static const EditPolicy $Desktop = EditPolicy(
    environment: EditEnvironment(
      platform: EditPlatform.desktop,
      width: EditWidthClass.wide,
      input: EditInputClass.pointer,
    ),
    undo: EditUndoScope.paint,
    asksOnToolCancel: {},
    asksOnClose: false,
    restsInCrop: true,
    shortcuts: EditShortcut.desktop,
    colours: ColorPalette.desktopPresets,
    recentColours: [],
    cancelsColours: true,
    typing: EditTypingPolicy.$Desktop,
  );

  /// A browser's behaviour, on a phone or a computer: which of the two it is
  /// shows in the live [environment], so take it from [forEnvironment].
  static const EditPolicy $Web = EditPolicy(
    environment: EditEnvironment(
      platform: EditPlatform.web,
      width: EditWidthClass.wide,
      input: EditInputClass.pointer,
    ),
    undo: EditUndoScope.everywhere,
    asksOnToolCancel: {},
    asksOnClose: true,
    typing: EditTypingPolicy.$Desktop,
  );

  /// The preset for [environment], which it carries.
  static EditPolicy forEnvironment(EditEnvironment environment) =>
      switch (environment.platform) {
        EditPlatform.android => $Android,
        EditPlatform.iOS => $IOS,
        EditPlatform.macOS || EditPlatform.desktop => $Desktop,
        EditPlatform.web => $Web,
      }.copyWith(environment: environment);

  /// Where the editor runs now: the platform whose tools are offered, the
  /// width that chooses the layout, and what the user points with.
  final EditEnvironment environment;

  /// Where undo and redo are offered.
  final EditUndoScope undo;

  /// The tools whose Cancel asks first when they changed something.
  final Set<EditTool> asksOnToolCancel;

  /// Whether closing the editor asks first when the recipe differs from the
  /// one it opened with.
  final bool asksOnClose;

  /// Whether the editor rests in the crop, with its frame on the picture and
  /// the bars around it, when no other tool is open. An item whose frame is
  /// fixed does on every platform.
  ///
  /// It is read once, when the item is open.
  final bool restsInCrop;

  /// The keys that are heard, and what they ask for.
  final Map<EditShortcut, List<EditKeys>> shortcuts;

  /// The colours that are always one tap away. Like [recentColours] they are
  /// read once, when the item is opened.
  final List<EditColor> colours;

  /// What the last colours the user made begin as, and how many are kept; with
  /// none there are only [colours].
  final List<EditColor> recentColours;

  /// Whether all colours are tried and then kept or given back: a way out that
  /// gives back the colour there was. Else what was picked last stays,
  /// whichever way they are closed.
  final bool cancelsColours;

  /// What becomes of the text that is typed.
  final EditTypingPolicy typing;

  /// The tools the host turns on beside the defaults.
  final Set<EditTool> turnedOn;

  /// The tools the host turns off.
  final Set<EditTool> turnedOff;

  /// How the video tools answer; null for the preset of the [environment]
  /// ([VideoEditPolicy.forEnvironment]). It is read once, when the item is
  /// opened.
  final VideoEditPolicy? video;

  /// How texts, stickers and photos on the picture behave, and the typefaces
  /// a text may have ([EntitiesPolicy.typefaces]); null for the preset of the
  /// [environment] ([EntitiesPolicy.forEnvironment]). It is read once, when
  /// the item is opened.
  final EntitiesPolicy? entities;

  /// The tools to show for a [kind] of source in [scenario]. Empty when the
  /// source cannot be edited here and goes as it is.
  Set<EditTool> toolsFor(EditScenario scenario, EditSourceKind kind) => scenario
      .tools
      .accessOn(environment.platform, kind)
      .withHost(turnedOn: turnedOn, turnedOff: turnedOff);

  /// What a session is told to make of a [kind] of source in [scenario], with
  /// the tools of [toolsFor].
  EditBrief briefFor(EditScenario scenario, EditSourceKind kind) => EditBrief(
    tools: toolsFor(scenario, kind),
    frame: scenario.frame,
    output: scenario.output,
    hdOutput: scenario.hdOutput,
    maxBytes: scenario.limits.maxBytes,
    alwaysResult: scenario.alwaysResult,
    workingSide: scenario.limits.workingSide,
    photoMoves: scenario.limits.photoMoves,
    photoAnimates: scenario.limits.photoAnimates,
    videoLimits: VideoEditLimits(
      minDuration: scenario.limits.minDuration,
      maxDuration: scenario.limits.maxDuration,
      alwaysMuted: scenario.limits.alwaysMuted,
      uploadLimit: scenario.limits.uploadLimit,
      hasCover:
          !scenario.limits.hasAvatarStart &&
          toolsFor(scenario, kind).contains(EditTool.cover),
      hasAvatarStart: scenario.limits.hasAvatarStart,
    ),
  );

  /// The behaviour of a session under this policy: undo goes past the tool
  /// where it is offered [EditUndoScope.everywhere].
  EditSessionPolicy get session => EditSessionPolicy(
    environment: environment,
    undoCrossesTools: undo == EditUndoScope.everywhere,
    video: video,
    entities: entities,
  );

  /// This policy with the given fields replaced; a [video] or [entities]
  /// that gives null goes back to the preset.
  EditPolicy copyWith({
    EditEnvironment? environment,
    EditUndoScope? undo,
    Set<EditTool>? asksOnToolCancel,
    bool? asksOnClose,
    bool? restsInCrop,
    Map<EditShortcut, List<EditKeys>>? shortcuts,
    List<EditColor>? colours,
    List<EditColor>? recentColours,
    bool? cancelsColours,
    EditTypingPolicy? typing,
    Set<EditTool>? turnedOn,
    Set<EditTool>? turnedOff,
    VideoEditPolicy? Function()? video,
    EntitiesPolicy? Function()? entities,
  }) => EditPolicy(
    environment: environment ?? this.environment,
    undo: undo ?? this.undo,
    asksOnToolCancel: asksOnToolCancel ?? this.asksOnToolCancel,
    asksOnClose: asksOnClose ?? this.asksOnClose,
    restsInCrop: restsInCrop ?? this.restsInCrop,
    shortcuts: shortcuts ?? this.shortcuts,
    colours: colours ?? this.colours,
    recentColours: recentColours ?? this.recentColours,
    cancelsColours: cancelsColours ?? this.cancelsColours,
    typing: typing ?? this.typing,
    turnedOn: turnedOn ?? this.turnedOn,
    turnedOff: turnedOff ?? this.turnedOff,
    video: video == null ? this.video : video(),
    entities: entities == null ? this.entities : entities(),
  );

  static bool _sameKeys(
    Map<EditShortcut, List<EditKeys>> one,
    Map<EditShortcut, List<EditKeys>> other,
  ) =>
      one.length == other.length &&
      one.entries.every((entry) => listEquals(other[entry.key], entry.value));

  @override
  bool operator ==(Object other) =>
      other is EditPolicy &&
      other.environment == environment &&
      other.undo == undo &&
      setEquals(other.asksOnToolCancel, asksOnToolCancel) &&
      other.asksOnClose == asksOnClose &&
      other.restsInCrop == restsInCrop &&
      _sameKeys(other.shortcuts, shortcuts) &&
      listEquals(other.colours, colours) &&
      listEquals(other.recentColours, recentColours) &&
      other.cancelsColours == cancelsColours &&
      other.typing == typing &&
      setEquals(other.turnedOn, turnedOn) &&
      setEquals(other.turnedOff, turnedOff) &&
      other.video == video &&
      other.entities == entities;

  @override
  int get hashCode => Object.hash(
    environment,
    undo,
    Object.hashAllUnordered(asksOnToolCancel),
    asksOnClose,
    restsInCrop,
    Object.hashAllUnordered(shortcuts.keys),
    Object.hashAll(colours),
    Object.hashAll(recentColours),
    cancelsColours,
    typing,
    Object.hashAllUnordered(turnedOn),
    Object.hashAllUnordered(turnedOff),
    video,
    entities,
  );
}
