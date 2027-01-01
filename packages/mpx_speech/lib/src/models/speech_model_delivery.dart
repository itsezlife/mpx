import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/models/speech_model_storage.dart';

/// Where the files that were asked for are. It ends with
/// [SpeechModelDelivery.ready] or [SpeechModelDelivery.failed].
@immutable
sealed class SpeechModelDelivery {
  const SpeechModelDelivery();

  /// They are being fetched.
  const factory SpeechModelDelivery.arriving(SpeechDownload download) =
      SpeechModelDelivery$Arriving;

  /// They are here.
  const factory SpeechModelDelivery.ready(SpeechModelSet files) =
      SpeechModelDelivery$Ready;

  /// They are not here and do not come.
  const factory SpeechModelDelivery.failed(SpeechDeliveryFailure reason) =
      SpeechModelDelivery$Failed;
}

/// See [SpeechModelDelivery.arriving].
final class SpeechModelDelivery$Arriving extends SpeechModelDelivery {
  /// Creates the state.
  const SpeechModelDelivery$Arriving(this.download);

  /// How far they are, together.
  final SpeechDownload download;

  @override
  bool operator ==(Object other) =>
      other is SpeechModelDelivery$Arriving && other.download == download;

  @override
  int get hashCode => Object.hash(SpeechModelDelivery$Arriving, download);

  @override
  String toString() => 'SpeechModelDelivery.arriving($download)';
}

/// See [SpeechModelDelivery.ready].
final class SpeechModelDelivery$Ready extends SpeechModelDelivery {
  /// Creates the state.
  const SpeechModelDelivery$Ready(this.files);

  /// The files.
  final SpeechModelSet files;

  @override
  bool operator ==(Object other) =>
      other is SpeechModelDelivery$Ready && other.files == files;

  @override
  int get hashCode => Object.hash(SpeechModelDelivery$Ready, files);

  @override
  String toString() => 'SpeechModelDelivery.ready($files)';
}

/// See [SpeechModelDelivery.failed].
final class SpeechModelDelivery$Failed extends SpeechModelDelivery {
  /// Creates the state.
  const SpeechModelDelivery$Failed(this.reason);

  /// Why.
  final SpeechDeliveryFailure reason;

  @override
  bool operator ==(Object other) =>
      other is SpeechModelDelivery$Failed && other.reason == reason;

  @override
  int get hashCode => Object.hash(SpeechModelDelivery$Failed, reason);

  @override
  String toString() => 'SpeechModelDelivery.failed(${reason.name})';
}

/// Why files do not come.
enum SpeechDeliveryFailure {
  /// No model can be kept or read on this device.
  unavailable,

  /// No list has them.
  notOffered,

  /// They are only fetched when a person asks for them: by the rules of
  /// automatic downloads, or because the person paused them.
  notAllowed,

  /// They were fetched and did not arrive, or arrived broken.
  didNotArrive,
}

/// The files an engine loads together.
@immutable
final class SpeechModelSet {
  /// Creates a set.
  const SpeechModelSet({
    required this.detector,
    this.recogniser,
    this.identifier,
    this.paragraphs,
  });

  /// The recogniser; null when none was asked for.
  final SpeechModelData? recogniser;

  /// Finds where somebody speaks.
  final SpeechModelData detector;

  /// Tells which language is spoken; null when it is not here.
  final SpeechModelData? identifier;

  /// Makes paragraphs; null when it is not here.
  final SpeechModelData? paragraphs;

  @override
  bool operator ==(Object other) =>
      other is SpeechModelSet &&
      other.recogniser == recogniser &&
      other.detector == detector &&
      other.identifier == identifier &&
      other.paragraphs == paragraphs;

  @override
  int get hashCode => Object.hash(recogniser, detector, identifier, paragraphs);

  @override
  String toString() =>
      'SpeechModelSet($recogniser, $detector, $identifier, $paragraphs)';
}
