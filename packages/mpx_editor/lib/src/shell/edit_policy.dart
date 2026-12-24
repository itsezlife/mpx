import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';
import 'package:mpx_editor/src/policy/edit_tool.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/edit_scenario.dart';
import 'package:mpx_editor/src/video/video.dart';

/// Where the user is offered undo and redo. The history is one either way.
enum EditUndoScope {
  /// Inside the paint tool, for its own steps.
  paint,

  /// Everywhere, for every step.
  everywhere,
}

/// How the full editor behaves: where undo shows, when it asks before
/// dropping changes, and the tools a host turned on or off.
///
/// | | [$Android] | [$IOS] | [$Desktop] | [$Web] |
/// | --- | --- | --- | --- | --- |
/// | Undo and redo | in paint | in paint | in paint | everywhere |
/// | Asks when a changed tool is cancelled | colour, paint, text, stickers | no | no | no |
/// | Asks when a changed editor is closed | no | yes | no | yes |
///
/// Only behaviour differs between them: the look is one, and the layout
/// follows the window's width on each. An engine's own rules (gestures,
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
    this.turnedOn = const {},
    this.turnedOff = const {},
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

  /// The tools the host turns on beside the defaults.
  final Set<EditTool> turnedOn;

  /// The tools the host turns off.
  final Set<EditTool> turnedOff;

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
  );

  /// This policy with the given fields replaced.
  EditPolicy copyWith({
    EditEnvironment? environment,
    EditUndoScope? undo,
    Set<EditTool>? asksOnToolCancel,
    bool? asksOnClose,
    Set<EditTool>? turnedOn,
    Set<EditTool>? turnedOff,
  }) => EditPolicy(
    environment: environment ?? this.environment,
    undo: undo ?? this.undo,
    asksOnToolCancel: asksOnToolCancel ?? this.asksOnToolCancel,
    asksOnClose: asksOnClose ?? this.asksOnClose,
    turnedOn: turnedOn ?? this.turnedOn,
    turnedOff: turnedOff ?? this.turnedOff,
  );

  @override
  bool operator ==(Object other) =>
      other is EditPolicy &&
      other.environment == environment &&
      other.undo == undo &&
      setEquals(other.asksOnToolCancel, asksOnToolCancel) &&
      other.asksOnClose == asksOnClose &&
      setEquals(other.turnedOn, turnedOn) &&
      setEquals(other.turnedOff, turnedOff);

  @override
  int get hashCode => Object.hash(
    environment,
    undo,
    Object.hashAllUnordered(asksOnToolCancel),
    asksOnClose,
    Object.hashAllUnordered(turnedOn),
    Object.hashAllUnordered(turnedOff),
  );
}
