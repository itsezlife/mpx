import 'package:flutter/foundation.dart';

/// How a recording is heard, the same on every platform. What it may take of
/// the device, its longest length among it, is `SpeechEnginePolicy`'s.
@immutable
final class ClipHearingPolicy {
  /// Creates a policy. The values that are not given are the default's.
  const ClipHearingPolicy({
    this.silenceBefore = const Duration(milliseconds: 250),
    this.tellsEvery = const Duration(milliseconds: 500),
    this.waitsForFile = const Duration(seconds: 120),
    this.waitsForIdentifier = const Duration(seconds: 30),
    this.piece = const Duration(seconds: 4),
  });

  /// Silence the recogniser hears first: without it, it can miss a word the
  /// recording begins with. It is not in the times of the words.
  final Duration silenceBefore;

  /// How often the text so far is told at most.
  final Duration tellsEvery;

  /// How long a file may take to come.
  final Duration waitsForFile;

  /// How long the identifier may take to come. Without it the recording is
  /// heard in the likeliest language.
  final Duration waitsForIdentifier;

  /// How much sound is decoded at once.
  final Duration piece;

  /// A copy with the given values replaced.
  ClipHearingPolicy copyWith({
    Duration? silenceBefore,
    Duration? tellsEvery,
    Duration? waitsForFile,
    Duration? waitsForIdentifier,
    Duration? piece,
  }) => ClipHearingPolicy(
    silenceBefore: silenceBefore ?? this.silenceBefore,
    tellsEvery: tellsEvery ?? this.tellsEvery,
    waitsForFile: waitsForFile ?? this.waitsForFile,
    waitsForIdentifier: waitsForIdentifier ?? this.waitsForIdentifier,
    piece: piece ?? this.piece,
  );
}
