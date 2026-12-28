import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues_example/haptic_samples.dart';

void main() => runApp(const MaterialApp(home: CuesPage()));

/// A tick, the haptics by name, and a claim that stands for a recording: it
/// opens no microphone, so it shows the player's own rule, not the system's.
class CuesPage extends StatefulWidget {
  const CuesPage({super.key});

  @override
  State<CuesPage> createState() => _CuesPageState();
}

class _CuesPageState extends State<CuesPage> {
  static const SampleSource _tick = SampleSource.asset('assets/tick.wav');

  static final SoundPlatform _platform =
      defaultTargetPlatform == TargetPlatform.android
      ? SoundPlatform.android
      : SoundPlatform.ios;

  final PolicySoundArbiter _arbiter = PolicySoundArbiter(
    policy: SoundPolicies.of(_platform),
    hands: AndroidSoundHands.open() ?? AppleSoundHands(),
  );
  late final PolicySamplePlayer _samples = PolicySamplePlayer(
    arbiter: _arbiter,
    hands: PlatformSampleHands.forPlatform()!,
    policy: SamplePolicies.of(_platform),
  );
  late final HapticPlayer _haptics = PlatformHapticPlayer.forPlatform(
    arbiter: _arbiter,
  );
  SoundHandle? _recording;

  /// The best tier of Android's haptics to use, so that each can be felt.
  AndroidHapticTier _highest = AndroidHapticTier.primitives;

  HapticPlayer get _haptic => defaultTargetPlatform == TargetPlatform.android
      ? AndroidHapticPlayer(highest: _highest)
      : _haptics;

  @override
  void initState() {
    super.initState();
    unawaited(_samples.load(_tick));
  }

  @override
  void dispose() {
    _recording?.dispose();
    unawaited(_samples.dispose());
    unawaited(_arbiter.dispose());
    super.dispose();
  }

  void _record(bool records) => setState(() {
    _recording?.dispose();
    _recording = records
        ? _arbiter.file(const SoundClaim(SoundKind.voiceRecording))
        : null;
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('mpx_cues')),
    body: ListView(
      children: [
        SwitchListTile(
          title: const Text('As if the microphone recorded'),
          value: _recording != null,
          onChanged: _record,
        ),
        for (final use in SampleUse.values)
          ListTile(
            title: Text('A sample: ${use.name}'),
            onTap: () => _samples.play(_tick, use: use),
          ),
        if (defaultTargetPlatform == TargetPlatform.android)
          SegmentedButton(
            segments: [
              for (final tier in AndroidHapticTier.values)
                ButtonSegment(value: tier, label: Text(tier.name)),
            ],
            selected: {_highest},
            onSelectionChanged: (tiers) =>
                setState(() => _highest = tiers.single),
          ),
        for (final kind in HapticKind.values)
          ListTile(title: Text(kind.name), onTap: () => _haptic.play(kind)),
        for (final MapEntry(key: what, value: pattern) in hapticSamples.entries)
          ListTile(
            title: Text('A pattern: $what'),
            subtitle: Text(_haptic.patternSupport.name),
            onTap: () => _haptic.playPattern(pattern),
          ),
      ],
    ),
  );
}
