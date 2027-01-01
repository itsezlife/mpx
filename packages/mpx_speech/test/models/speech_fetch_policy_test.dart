import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/mpx_speech.dart';

void main() {
  String lettersOf(Set<SpeechNetwork> networks) =>
      [for (final network in networks) network.name[0]].join();

  for (final (platform, missing, updates, identifier) in [
    (SoundPlatform.android, 'um', 'u', 'umr'),
    (SoundPlatform.ios, 'umr', 'u', 'umr'),
    (SoundPlatform.desktop, 'umr', 'umr', 'umr'),
    (SoundPlatform.web, 'u', 'u', 'u'),
  ]) {
    test('${platform.name}: what comes by itself, and where', () {
      final policy = SpeechFetchPolicy.of(platform);
      expect(lettersOf(policy.missingOn), missing);
      expect(lettersOf(policy.updatesOn), updates);
      expect(lettersOf(policy.identifierUpdatesOn), identifier);
      expect(policy.whileSavingPower, isFalse);

      final spared = policy.onlyOn({SpeechNetwork.unmetered});
      expect(lettersOf(spared.missingOn), 'u');
      expect(lettersOf(spared.updatesOn), 'u');
      expect(lettersOf(spared.identifierUpdatesOn), 'u');
      expect(spared.goesOnAfter, policy.goesOnAfter);
    });
  }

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
      ('default', SpeechFetchPolicy.ios, kind, false, false, 'umr'),
    (
      'default',
      SpeechFetchPolicy.ios,
      SpeechModelKind.recogniser,
      true,
      false,
      'u',
    ),
    (
      'default',
      SpeechFetchPolicy.ios,
      SpeechModelKind.detector,
      true,
      false,
      'u',
    ),
    (
      'default',
      SpeechFetchPolicy.ios,
      SpeechModelKind.paragraphs,
      true,
      false,
      'u',
    ),
    (
      'default',
      SpeechFetchPolicy.ios,
      SpeechModelKind.identifier,
      true,
      false,
      'umr',
    ),
    for (final kind in SpeechModelKind.values)
      for (final isUpdate in [false, true]) ...[
        ('default', SpeechFetchPolicy.ios, kind, isUpdate, true, ''),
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
