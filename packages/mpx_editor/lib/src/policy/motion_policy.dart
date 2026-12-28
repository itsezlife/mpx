import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';

/// How the host's animated content comes out of an edit: whether at all, how
/// large, and how long a photo lasts that becomes a video by it.
///
/// | | [$Android] | [$IOS], macOS | [none] |
/// | --- | --- | --- | --- |
/// | [isSupported] | yes | yes | no: it stands still in the result |
/// | [photoLongest] | 3 s | 6 s | |
/// | the rest | as the fields say | the same | |
@immutable
final class MotionPolicy {
  /// Creates a policy.
  const MotionPolicy({
    this.isSupported = true,
    this.maxSide = side,
    this.maxFrameRate = rate,
    this.maxBytes = 100 * 1000 * 1000,
    this.photoLongest = const Duration(seconds: 3),
    this.photoShortest = const Duration(seconds: 1),
    this.photoSide = 854,
    this.photoFrameRate = 30,
  }) : assert(maxSide > 0 && maxFrameRate > 0, 'Nothing would be drawn.'),
       assert(maxBytes > 0, 'maxBytes must be positive.');

  /// Android's.
  static const MotionPolicy $Android = MotionPolicy();

  /// That of iOS, and of macOS, whose video code is the same.
  static const MotionPolicy $IOS = MotionPolicy(
    photoLongest: Duration(seconds: 6),
  );

  /// Where nothing lays moving pictures over a video: what the host has moving
  /// stands still, in the editor and in the result.
  static const MotionPolicy none = MotionPolicy(isSupported: false);

  /// The preset for [environment].
  static MotionPolicy forEnvironment(EditEnvironment environment) =>
      switch (environment.platform) {
        EditPlatform.android => $Android,
        EditPlatform.iOS || EditPlatform.macOS => $IOS,
        EditPlatform.desktop || EditPlatform.web => none,
      };

  /// The default [maxSide].
  static const int side = 512;

  /// The default [maxFrameRate].
  static const int rate = 30;

  /// Whether the result can have content that moves.
  final bool isSupported;

  /// The longest side of a frame, in pixels.
  final int maxSide;

  /// The most frames a second.
  final int maxFrameRate;

  /// The most bytes the frames of one edit take together. Content that would
  /// go over it is written smaller; see `LoopBudget`.
  final int maxBytes;

  /// The longest a photo with moving content lasts.
  final Duration photoLongest;

  /// The shortest it lasts; content that is over sooner plays again.
  final Duration photoShortest;

  /// The longest side of the video such a photo becomes, in pixels.
  final int photoSide;

  /// That video's frames a second.
  final int photoFrameRate;

  /// How long a photo lasts over which content of [periods] plays: until all
  /// of it begins again at once, within [photoShortest] and [photoLongest], and
  /// no longer than [limit].
  Duration photoLength(Iterable<Duration> periods, {Duration? limit}) {
    final longest = limit != null && limit < photoLongest
        ? limit
        : photoLongest;
    var length = 1;
    for (final period in periods) {
      // Periods are measured, not chosen: in microseconds two that belong
      // together have no multiple in common.
      final own = (period.inMicroseconds / 1000).round();
      if (own <= 0) continue;
      length = length ~/ length.gcd(own) * own;
      if (length >= longest.inMilliseconds) return longest;
    }
    while (length < photoShortest.inMilliseconds) {
      length *= 2;
    }
    final whole = Duration(milliseconds: length);
    return whole < longest ? whole : longest;
  }

  /// This policy with the given fields replaced.
  MotionPolicy copyWith({
    bool? isSupported,
    int? maxSide,
    int? maxFrameRate,
    int? maxBytes,
    Duration? photoLongest,
    Duration? photoShortest,
    int? photoSide,
    int? photoFrameRate,
  }) => MotionPolicy(
    isSupported: isSupported ?? this.isSupported,
    maxSide: maxSide ?? this.maxSide,
    maxFrameRate: maxFrameRate ?? this.maxFrameRate,
    maxBytes: maxBytes ?? this.maxBytes,
    photoLongest: photoLongest ?? this.photoLongest,
    photoShortest: photoShortest ?? this.photoShortest,
    photoSide: photoSide ?? this.photoSide,
    photoFrameRate: photoFrameRate ?? this.photoFrameRate,
  );

  @override
  bool operator ==(Object other) =>
      other is MotionPolicy &&
      other.isSupported == isSupported &&
      other.maxSide == maxSide &&
      other.maxFrameRate == maxFrameRate &&
      other.maxBytes == maxBytes &&
      other.photoLongest == photoLongest &&
      other.photoShortest == photoShortest &&
      other.photoSide == photoSide &&
      other.photoFrameRate == photoFrameRate;

  @override
  int get hashCode => Object.hash(
    isSupported,
    maxSide,
    maxFrameRate,
    maxBytes,
    photoLongest,
    photoShortest,
    photoSide,
    photoFrameRate,
  );
}
