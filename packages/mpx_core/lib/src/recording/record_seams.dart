import 'dart:async';

import 'package:mpx_core/src/recording/growing_output.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';

/// Where a host keeps the take of an owner that is away, and the kind it last
/// recorded.
///
/// ## Contract
///
/// - One take per owner key; a new one replaces it. Keys are compared by
///   equality.
/// - Whether the kind is kept per key or for the whole app, and whether
///   anything survives a restart, is the host's choice.
/// - What a store cannot read is absent, never an exception.
///
/// `RecordTakeStoreContract` (in `testing.dart`) holds every implementation
/// to this.
abstract interface class RecordTakeStore {
  /// The take kept under [ownerKey], or null.
  Future<RecordedTake?> read(Object ownerKey);

  /// Keeps [take] under [ownerKey].
  Future<void> write(Object ownerKey, RecordedTake take);

  /// Forgets the take under [ownerKey].
  Future<void> delete(Object ownerKey);

  /// The kind last chosen, as far as [ownerKey] is concerned; null when none
  /// was.
  Future<RecordKind?> readKind(Object ownerKey);

  /// Remembers that [kind] was chosen at [ownerKey].
  Future<void> writeKind(Object ownerKey, RecordKind kind);
}

/// Where a finished take goes.
///
/// ## Contract
///
/// - [send] completes once the take is the host's: true when it was taken,
///   false when it was not and stays with the session. It does not wait for
///   the network.
/// - [begin] comes before the [send] of the same recording, if at all, and
///   its output's path is then the take's. A cut or cancelled recording
///   discards the output; a cut one is sent as a new file.
/// - A sender that never reads early ignores [begin].
///
/// `RecordSenderContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class RecordSender {
  /// Lets the host read a recording of [ownerKey] while it grows.
  void begin(Object ownerKey, GrowingOutput output);

  /// Hands over [take], whole and cut.
  Future<bool> send(Object ownerKey, RecordedTake take);
}

/// What a host answers when a recording is about to be sent.
sealed class RecordSendAnswer {
  const RecordSendAnswer();

  /// Send it.
  const factory RecordSendAnswer.send() = RecordSendAnswer$Send;

  /// Do not; the recording goes on as if nothing was asked.
  const factory RecordSendAnswer.no() = RecordSendAnswer$No;

  /// Stop recording and wait for [decision], as when the user picks a time.
  /// True sends the take; false leaves it in its preview.
  const factory RecordSendAnswer.wait(Future<bool> decision) =
      RecordSendAnswer$Wait;
}

/// See [RecordSendAnswer.send].
final class RecordSendAnswer$Send extends RecordSendAnswer {
  /// Creates the answer.
  const RecordSendAnswer$Send();
}

/// See [RecordSendAnswer.no].
final class RecordSendAnswer$No extends RecordSendAnswer {
  /// Creates the answer.
  const RecordSendAnswer$No();
}

/// See [RecordSendAnswer.wait].
final class RecordSendAnswer$Wait extends RecordSendAnswer {
  /// Creates the answer.
  const RecordSendAnswer$Wait(this.decision);

  /// The answer to come.
  final Future<bool> decision;
}

/// What a session asks its host. The host shows why it said no; the session
/// knows none of its reasons.
final class RecordRules {
  /// Creates rules; each allows everything but view once until given.
  const RecordRules({
    this.mayStart = _always,
    this.maySend = _send,
    this.offersViewOnce = _never,
  });

  /// Whether a recording may start.
  final FutureOr<bool> Function(Object ownerKey, RecordKind kind) mayStart;

  /// Whether the recording may be sent now.
  final RecordSendAnswer Function(Object ownerKey, RecordKind kind) maySend;

  /// Whether the recording may be opened only once.
  final bool Function(Object ownerKey, RecordKind kind) offersViewOnce;

  static bool _always(Object ownerKey, RecordKind kind) => true;

  static bool _never(Object ownerKey, RecordKind kind) => false;

  static RecordSendAnswer _send(Object ownerKey, RecordKind kind) =>
      const RecordSendAnswer.send();
}
