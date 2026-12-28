import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

void main() {
  const speaker = SoundOutput.speakerUnlessHeadset();
  const earpiece = SoundOutput.earpiece();

  SoundDecision hold(
    List<SoundKind> kinds, {
    SoundStance stance = SoundStance.take,
    SoundOutput output = speaker,
    SoundInput? input,
  }) => SoundDecision.hold(
    kinds: kinds,
    stance: stance,
    output: output,
    input: input,
  );

  for (final (name, decision, setup) in <(String, SoundDecision, Object?)>[
    (
      'a video',
      hold([SoundKind.videoSound]),
      const AppleSoundSetup(AppleSoundCategory.playback),
    ),
    (
      'music beside other apps',
      hold([SoundKind.music], stance: SoundStance.mix),
      const AppleSoundSetup(
        AppleSoundCategory.playback,
        options: {AppleSoundOption.mixWithOthers},
      ),
    ),
    (
      'music over quieter apps',
      hold([SoundKind.music], stance: SoundStance.duckOthers),
      const AppleSoundSetup(
        AppleSoundCategory.playback,
        options: {AppleSoundOption.duckOthers},
      ),
    ),
    (
      'music that takes the sound for a while',
      hold([SoundKind.music], stance: SoundStance.takeBriefly),
      const AppleSoundSetup(AppleSoundCategory.playback),
    ),
    (
      'V-20: a voice at the ear',
      hold([SoundKind.voiceMessage], output: earpiece),
      const AppleSoundSetup(
        AppleSoundCategory.playAndRecord,
        options: {AppleSoundOption.allowBluetoothMusic},
      ),
    ),
    (
      'V-20: a voice recorded by hand',
      hold([SoundKind.voiceRecording], input: const SoundInput.headset()),
      const AppleSoundSetup(
        AppleSoundCategory.playAndRecord,
        options: {AppleSoundOption.allowBluetoothHandsFree},
        prefersSpeaker: true,
        input: SoundInput.headset(),
      ),
    ),
    (
      'V-20: a voice recorded at the ear',
      hold(
        [SoundKind.voiceRecording],
        output: earpiece,
        input: const SoundInput.headset(),
      ),
      const AppleSoundSetup(
        AppleSoundCategory.playAndRecord,
        options: {AppleSoundOption.allowBluetoothHandsFree},
        input: SoundInput.headset(),
      ),
    ),
    (
      'V-05: a round recorded beside music',
      hold(
        [SoundKind.music, SoundKind.roundRecording],
        stance: SoundStance.mix,
        input: const SoundInput.system(),
      ),
      const AppleSoundSetup(
        AppleSoundCategory.playAndRecord,
        options: {
          AppleSoundOption.allowBluetoothHandsFree,
          AppleSoundOption.mixWithOthers,
        },
        prefersSpeaker: true,
      ),
    ),
    (
      'a recording with a microphone of its own',
      hold([SoundKind.voiceRecording], input: const SoundInput.device('usb')),
      const AppleSoundSetup(
        AppleSoundCategory.playAndRecord,
        options: {AppleSoundOption.allowBluetoothHandsFree},
        prefersSpeaker: true,
        input: SoundInput.device('usb'),
      ),
    ),
    (
      'a call',
      hold(
        [SoundKind.call],
        output: earpiece,
        input: const SoundInput.headset(),
      ),
      const AppleSoundSetup(
        AppleSoundCategory.playAndRecord,
        mode: AppleSoundMode.voiceChat,
        options: {
          AppleSoundOption.allowBluetoothHandsFree,
          AppleSoundOption.allowBluetoothMusic,
          AppleSoundOption.mixWithOthers,
        },
        input: SoundInput.headset(),
      ),
    ),
    (
      'V-06: rest',
      const SoundDecision.rest(SoundResting.ambient),
      const AppleSoundSetup(AppleSoundCategory.ambient),
    ),
    (
      'rest that silences others',
      const SoundDecision.rest(SoundResting.soloAmbient),
      const AppleSoundSetup(AppleSoundCategory.soloAmbient),
    ),
    (
      'rest that leaves all as it is',
      const SoundDecision.rest(SoundResting.unchanged),
      null,
    ),
  ]) {
    test(name, () => expect(AppleSoundSetup.of(decision), setup));
  }

  test('a copy changes what it is told', () {
    const setup = AppleSoundSetup(
      AppleSoundCategory.playback,
      options: {AppleSoundOption.mixWithOthers},
    );
    expect(setup.copyWith(), setup);
    expect(
      setup.copyWith(
        category: AppleSoundCategory.playAndRecord,
        mode: AppleSoundMode.moviePlayback,
        options: const {},
        prefersSpeaker: true,
        input: const SoundInput.headset(),
      ),
      const AppleSoundSetup(
        AppleSoundCategory.playAndRecord,
        mode: AppleSoundMode.moviePlayback,
        prefersSpeaker: true,
        input: SoundInput.headset(),
      ),
    );
    expect(
      const AppleSoundSetup(
        AppleSoundCategory.playback,
        options: {AppleSoundOption.mixWithOthers},
      ).hashCode,
      setup.hashCode,
    );
  });
}
