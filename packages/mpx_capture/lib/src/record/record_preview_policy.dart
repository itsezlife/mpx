import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// What a preview does once a handle of its cut is let go.
enum RecordTrimRelease {
  /// It plays from the start of the kept part, if it played before.
  playsOn,

  /// It plays, always: from the start after the first handle, and the last
  /// moment ([RecordPreviewPolicy.lastMoment]) after the second.
  plays,

  /// It stands still at the start of the kept part.
  stops,
}

/// How the take of a preview is heard, as one replaceable value.
@immutable
final class RecordPreviewPolicy {
  /// Creates a policy.
  const RecordPreviewPolicy({
    this.release = RecordTrimRelease.stops,
    this.rewindsAtEnd = true,
    this.lastMoment = const Duration(seconds: 1),
    this.restartsWithin = const Duration(milliseconds: 60),
  });

  /// The preset of [platform].
  factory RecordPreviewPolicy.of(SoundPlatform platform) => switch (platform) {
    SoundPlatform.android => android,
    SoundPlatform.ios => ios,
    SoundPlatform.desktop || SoundPlatform.web => desktop,
  };

  /// Android: it stands at the end once it was heard.
  static const RecordPreviewPolicy android = RecordPreviewPolicy(
    release: RecordTrimRelease.playsOn,
    rewindsAtEnd: false,
  );

  /// iOS.
  static const RecordPreviewPolicy ios = RecordPreviewPolicy(
    release: RecordTrimRelease.plays,
  );

  /// The desktop and the web.
  static const RecordPreviewPolicy desktop = RecordPreviewPolicy();

  /// What a handle that is let go does.
  final RecordTrimRelease release;

  /// Whether it goes back to the start at the end. One that does not starts
  /// anew with the next play.
  final bool rewindsAtEnd;

  /// How much of the end is played after the second handle.
  final Duration lastMoment;

  /// A play this near to the end begins at the start.
  final Duration restartsWithin;

  /// A copy with the given values replaced.
  RecordPreviewPolicy copyWith({
    RecordTrimRelease? release,
    bool? rewindsAtEnd,
    Duration? lastMoment,
    Duration? restartsWithin,
  }) => RecordPreviewPolicy(
    release: release ?? this.release,
    rewindsAtEnd: rewindsAtEnd ?? this.rewindsAtEnd,
    lastMoment: lastMoment ?? this.lastMoment,
    restartsWithin: restartsWithin ?? this.restartsWithin,
  );

  @override
  bool operator ==(Object other) =>
      other is RecordPreviewPolicy &&
      other.release == release &&
      other.rewindsAtEnd == rewindsAtEnd &&
      other.lastMoment == lastMoment &&
      other.restartsWithin == restartsWithin;

  @override
  int get hashCode =>
      Object.hash(release, rewindsAtEnd, lastMoment, restartsWithin);
}
