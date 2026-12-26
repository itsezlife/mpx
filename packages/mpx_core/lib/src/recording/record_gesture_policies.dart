import 'package:mpx_core/src/recording/record_gesture_event.dart';
import 'package:mpx_core/src/recording/record_gesture_policy.dart';
import 'package:mpx_core/src/recording/record_gesture_rules.dart';
import 'package:mpx_core/src/recording/record_skin_policy.dart';
import 'package:mpx_core/src/sound/sound_policies.dart';

/// The presets: one [RecordGesturePolicy] per platform.
///
/// Each is a plain value to start from: replace a part with
/// [RecordGesturePolicy.copyWith], or write another.
abstract final class RecordGesturePolicies {
  /// The preset of [platform].
  static RecordGesturePolicy of(SoundPlatform platform) => switch (platform) {
    SoundPlatform.android => android,
    SoundPlatform.ios => ios,
    SoundPlatform.desktop => desktop,
    SoundPlatform.web => web,
  };

  /// Android's: hold, slide left over a share of the row to cancel, slide up
  /// to lock.
  static const RecordGesturePolicy android = RecordGesturePolicy(
    touch: _android,
    mouse: _android,
  );

  /// iOS's: the same gestures with ways of their own, where the speed of
  /// letting go counts too.
  static const RecordGesturePolicy ios = RecordGesturePolicy(
    touch: _ios,
    mouse: _ios,
  );

  /// The desktop's: hold the button and let go outside to cancel, move up to
  /// lock, or use the keys.
  static const RecordGesturePolicy desktop = RecordGesturePolicy(
    touch: _desktop,
    mouse: _desktop,
    keys: {...RecordKey.values},
  );

  /// The browser's, in a window of any width: click to record, click to send.
  static const RecordGesturePolicy web = RecordGesturePolicy(
    touch: _web,
    mouse: _web,
  );

  static const RecordPressRules _android = RecordPressRules.hold(
    hold: Duration(milliseconds: 150),
    holdsOnlyToSwitch: true,
    tapWithin: Duration(milliseconds: 100),
    slide: RecordSlideRules.byDistance(
      cancelAt: 140,
      cancelShare: 0.35,
      lockAt: 57,
      lockUnder: 0.3,
      releaseCancels: 0.55,
      stolenLocksUnder: 0.3,
      fromFirstMove: true,
      dictates: RecordDictationAim(
        commitsAt: 64,
        within: 20,
        from: 16,
        keepsWithin: 30,
        keepsFrom: 10,
      ),
    ),
  );

  static const RecordPressRules _ios = RecordPressRules.hold(
    hold: Duration(milliseconds: 190),
    guard: Duration(milliseconds: 400),
    slide: RecordSlideRules.byDistance(
      cancelAt: 150,
      lockAt: 110,
      lockFullAt: 105,
      releaseCancels: 100 / 150,
      releaseLocksAt: 60,
      flick: 400,
      keepsLargerAxis: true,
      countsWhileWaiting: true,
    ),
  );

  static const RecordPressRules _desktop = RecordPressRules.hold(
    hold: Duration(milliseconds: 120),
    tapWithin: Duration(milliseconds: 320),
    tapHint: RecordHint.kind,
    slide: RecordSlideRules.byPlace(),
    sendsOnPress: false,
  );

  static const RecordPressRules _web = RecordPressRules.click(
    menuAfter: Duration(milliseconds: 400),
  );
}
