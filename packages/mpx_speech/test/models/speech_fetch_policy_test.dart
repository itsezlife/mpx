import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_speech/mpx_speech.dart';

void main() {
  // What is fetched without being asked for: u on an unmetered network, m on a
  // metered one, r when roaming.
  const networks = {
    'u': SpeechNetwork.unmetered,
    'm': SpeechNetwork.metered,
    'r': SpeechNetwork.roaming,
    '-': SpeechNetwork.none,
  };
  for (final (policyName, policy, kind, isUpdate, isSavingPower, expected) in [
    for (final kind in SpeechModelKind.values)
      ('default', const SpeechFetchPolicy(), kind, false, false, 'umr'),
    (
      'default',
      const SpeechFetchPolicy(),
      SpeechModelKind.recogniser,
      true,
      false,
      'u',
    ),
    (
      'default',
      const SpeechFetchPolicy(),
      SpeechModelKind.detector,
      true,
      false,
      'u',
    ),
    (
      'default',
      const SpeechFetchPolicy(),
      SpeechModelKind.paragraphs,
      true,
      false,
      'u',
    ),
    (
      'default',
      const SpeechFetchPolicy(),
      SpeechModelKind.identifier,
      true,
      false,
      'umr',
    ),
    for (final kind in SpeechModelKind.values)
      for (final isUpdate in [false, true]) ...[
        ('default', const SpeechFetchPolicy(), kind, isUpdate, true, ''),
        ('when asked', SpeechFetchPolicy.whenAsked, kind, isUpdate, false, ''),
      ],
    (
      'careless',
      const SpeechFetchPolicy(whileSavingPower: true),
      SpeechModelKind.recogniser,
      false,
      true,
      'umr',
    ),
  ]) {
    test('$policyName: ${isUpdate ? 'a newer' : 'a missing'} ${kind.name}'
        '${isSavingPower ? ', saving power' : ''}: "$expected"', () {
      expect(
        [
          for (final MapEntry(key: letter, value: network) in networks.entries)
            if (policy.allows(
              kind,
              isUpdate: isUpdate,
              conditions: SpeechFetchConditions(
                network: network,
                isSavingPower: isSavingPower,
              ),
            ))
              letter,
        ].join(),
        expected,
      );
    });
  }
}
