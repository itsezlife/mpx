import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_cues/mpx_cues.dart';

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

  final PolicySoundArbiter _arbiter = PolicySoundArbiter(
    policy: SoundPolicies.ios,
    hands: AppleSoundHands(),
  );
  late final PolicySamplePlayer _samples = PolicySamplePlayer(
    arbiter: _arbiter,
    hands: PlatformSampleHands.forPlatform()!,
    policy: SamplePolicies.ios,
  );
  late final HapticPlayer _haptics = PlatformHapticPlayer.forPlatform(
    arbiter: _arbiter,
  )!;
  SoundHandle? _recording;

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
        ListTile(
          title: const Text('A sample'),
          onTap: () => _samples.play(_tick),
        ),
        for (final kind in HapticKind.values)
          ListTile(title: Text(kind.name), onTap: () => _haptics.play(kind)),
      ],
    ),
  );
}
