import 'package:flutter/foundation.dart';

/// A hint a record control may show.
enum RecordHint {
  /// Hold to record, not tap.
  hold,

  /// Slide to lock.
  lock,

  /// The recording can be paused.
  pause,

  /// The take can be opened only once.
  viewOnce,

  /// Recording on after a cut drops what was cut off. Asked before it does.
  trim,

  /// What the button records after its kind was switched.
  kind,
}

/// The platform's answers a skin needs and a session does not act on. A
/// session gives them out, so that a control and a player bar ask one place.
@immutable
final class RecordSkinPolicy {
  /// Creates a policy; without arguments nothing is shown.
  const RecordSkinPolicy({this.previewInBar = false, this.hints = const {}});

  /// Whether a player bar shows the preview while it plays.
  final bool previewInBar;

  /// The hints there are, each with how many times it is shown at most, or
  /// null for every time.
  final Map<RecordHint, int?> hints;

  /// Whether [hint] is shown once more after it was [shown] times. The host
  /// counts.
  bool shows(RecordHint hint, {required int shown}) {
    if (!hints.containsKey(hint)) return false;
    final most = hints[hint];
    return most == null || shown < most;
  }

  @override
  bool operator ==(Object other) =>
      other is RecordSkinPolicy &&
      other.previewInBar == previewInBar &&
      mapEquals(other.hints, hints);

  @override
  int get hashCode => Object.hash(
    previewInBar,
    Object.hashAllUnordered([
      for (final MapEntry(:key, :value) in hints.entries)
        Object.hash(key, value),
    ]),
  );
}
