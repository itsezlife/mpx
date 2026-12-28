import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// A moment at which the UI of this package is felt.
///
/// The UI names the moment and nothing else; an [MpxHapticsHook] decides what
/// it feels or sounds like.
enum MpxHapticMoment {
  /// A swipe over the grid began to select or deselect.
  swipeSelect,

  /// An item was not selected: a limit or a rule of the host refused it. Only
  /// where `LibraryGridPolicy.errorHaptic` asks for it.
  refusal,

  /// A selected item was lifted to be moved among the others.
  lift,

  /// A lifted item was let go.
  drop,
}

/// Plays a [MpxHapticMoment], or leaves it out.
typedef MpxHapticsHook = void Function(MpxHapticMoment moment);

/// Gives every moment of the UI below to [onMoment] in place of the system's
/// haptics, so a host points it at a cue layer of its own.
///
/// Above the app's navigator it serves the whole app. Around a picker it
/// serves that picker, the viewer it opens included.
///
/// ```dart
/// MpxHapticsScope(
///   onMoment: (moment) => switch (moment) {
///     MpxHapticMoment.refusal => cues.play(MyCue.denied),
///     _ => MpxHapticsScope.system(moment),
///   },
///   child: app,
/// )
/// ```
class MpxHapticsScope extends InheritedWidget {
  /// Gives the moments below to [onMoment].
  const MpxHapticsScope({
    required this.onMoment,
    required super.child,
    super.key,
  });

  /// Gets every moment.
  final MpxHapticsHook onMoment;

  /// The hook of the closest scope, or [system] where there is none.
  ///
  /// Registers [context] as a dependent of the scope.
  static MpxHapticsHook of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MpxHapticsScope>()?.onMoment ??
      system;

  /// Plays [moment] with the system's haptics: the default.
  static void system(MpxHapticMoment moment) => unawaited(switch (moment) {
    MpxHapticMoment.swipeSelect ||
    MpxHapticMoment.drop => HapticFeedback.selectionClick(),
    MpxHapticMoment.refusal => HapticFeedback.heavyImpact(),
    MpxHapticMoment.lift => HapticFeedback.mediumImpact(),
  });

  @override
  bool updateShouldNotify(MpxHapticsScope oldWidget) =>
      onMoment != oldWidget.onMoment;
}
