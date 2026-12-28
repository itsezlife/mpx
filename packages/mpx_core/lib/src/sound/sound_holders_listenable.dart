import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/sound/sound_arbiter.dart';
import 'package:mpx_core/src/sound/sound_claim.dart';

/// Who sounds now, for a widget: [SoundArbiter.holders] as a
/// [ValueListenable].
///
/// The arbiter itself is pure Dart and knows nothing of Flutter. This listens
/// to it only while something listens here, so it needs no disposing.
final class SoundHoldersListenable
    implements ValueListenable<List<SoundClaim>> {
  /// Creates a listenable over [arbiter].
  const SoundHoldersListenable(this.arbiter);

  /// The arbiter whose holders these are.
  final SoundArbiter arbiter;

  @override
  List<SoundClaim> get value => arbiter.holders;

  @override
  void addListener(VoidCallback listener) =>
      arbiter.addHoldersListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      arbiter.removeHoldersListener(listener);
}
