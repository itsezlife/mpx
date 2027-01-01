import 'package:flutter/foundation.dart';
import 'package:mpx_speech/src/models/speech_model_file.dart';

/// What the network costs.
enum SpeechNetwork {
  /// There is none.
  none,

  /// Not paid for by the byte.
  unmetered,

  /// Paid for by the byte, or to be spared.
  metered,

  /// Metered, and abroad.
  roaming,
}

/// What a [SpeechFetchPolicy] goes by.
@immutable
final class SpeechFetchConditions {
  /// Creates the conditions. Without any, nothing speaks against a download.
  const SpeechFetchConditions({
    this.network = SpeechNetwork.unmetered,
    this.isSavingPower = false,
  });

  /// The network in use. A host that lost it for a moment had better say the
  /// last one.
  final SpeechNetwork network;

  /// Whether the device saves power.
  final bool isSavingPower;
}

/// Which files are fetched without a person asking for them, and how a fetch
/// holds out. What a person asks for is fetched always.
@immutable
final class SpeechFetchPolicy {
  /// Creates a policy. The values that are not given are the default's.
  const SpeechFetchPolicy({
    this.missingOn = _any,
    this.updatesOn = const {SpeechNetwork.unmetered},
    this.identifierUpdatesOn = _any,
    this.whileSavingPower = false,
    this.goesOnAfter = const [
      Duration(seconds: 1),
      Duration(seconds: 5),
      Duration(seconds: 15),
    ],
    this.stalledAfter = const Duration(seconds: 120),
    this.tellsEvery = const Duration(milliseconds: 100),
  });

  /// Fetches nothing that was not asked for, as when a person turned automatic
  /// downloads off.
  static const SpeechFetchPolicy whenAsked = SpeechFetchPolicy(
    missingOn: {},
    updatesOn: {},
    identifierUpdatesOn: {},
  );

  static const Set<SpeechNetwork> _any = {
    SpeechNetwork.unmetered,
    SpeechNetwork.metered,
    SpeechNetwork.roaming,
  };

  /// The networks a file that is needed and missing is fetched on.
  final Set<SpeechNetwork> missingOn;

  /// The networks a newer revision of a file that is here is fetched on.
  final Set<SpeechNetwork> updatesOn;

  /// The same for the identifier, whose old revision does not know the
  /// languages that came since.
  final Set<SpeechNetwork> identifierUpdatesOn;

  /// Whether any of it happens while the device saves power.
  final bool whileSavingPower;

  /// How long a transfer that broke waits before it goes on, each time it
  /// breaks without having brought anything. After the last it has failed.
  final List<Duration> goesOnAfter;

  /// How long nothing may arrive before a transfer counts as broken.
  final Duration stalledAfter;

  /// How often at most progress is told.
  final Duration tellsEvery;

  /// Whether a file of [kind] is fetched by itself under [conditions]; an
  /// [isUpdate] when an older revision is here.
  bool allows(
    SpeechModelKind kind, {
    required bool isUpdate,
    required SpeechFetchConditions conditions,
  }) {
    if (conditions.isSavingPower && !whileSavingPower) return false;
    final networks = switch (kind) {
      _ when !isUpdate => missingOn,
      SpeechModelKind.identifier => identifierUpdatesOn,
      SpeechModelKind.recogniser ||
      SpeechModelKind.detector ||
      SpeechModelKind.paragraphs => updatesOn,
    };
    return networks.contains(conditions.network);
  }

  /// A copy with the given values replaced.
  SpeechFetchPolicy copyWith({
    Set<SpeechNetwork>? missingOn,
    Set<SpeechNetwork>? updatesOn,
    Set<SpeechNetwork>? identifierUpdatesOn,
    bool? whileSavingPower,
    List<Duration>? goesOnAfter,
    Duration? stalledAfter,
    Duration? tellsEvery,
  }) => SpeechFetchPolicy(
    missingOn: missingOn ?? this.missingOn,
    updatesOn: updatesOn ?? this.updatesOn,
    identifierUpdatesOn: identifierUpdatesOn ?? this.identifierUpdatesOn,
    whileSavingPower: whileSavingPower ?? this.whileSavingPower,
    goesOnAfter: goesOnAfter ?? this.goesOnAfter,
    stalledAfter: stalledAfter ?? this.stalledAfter,
    tellsEvery: tellsEvery ?? this.tellsEvery,
  );
}
