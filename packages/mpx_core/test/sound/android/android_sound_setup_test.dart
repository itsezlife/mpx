import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

void main() {
  const speaker = SoundOutput.speakerUnlessHeadset();
  const earpiece = SoundOutput.earpiece();

  SoundDecision$Hold hold(
    List<SoundKind> kinds, {
    SoundStance stance = SoundStance.take,
    SoundOutput output = speaker,
    SoundInput? input,
  }) => SoundDecision$Hold(
    kinds: kinds,
    stance: stance,
    output: output,
    input: input,
  );

  for (final (name, decision, setup)
      in <(String, SoundDecision$Hold, AndroidSoundSetup)>[
        (
          'a video beside other apps asks for no focus',
          hold([SoundKind.videoSound], stance: SoundStance.mix),
          const AndroidSoundSetup(content: AndroidSoundContent.movie),
        ),
        (
          'music that takes the sound',
          hold([SoundKind.music]),
          const AndroidSoundSetup(
            focus: AndroidSoundFocus.gain,
            content: AndroidSoundContent.music,
          ),
        ),
        (
          'a voice over quieter apps',
          hold([SoundKind.voiceMessage], stance: SoundStance.duckOthers),
          const AndroidSoundSetup(
            focus: AndroidSoundFocus.gainTransientMayDuck,
          ),
        ),
        (
          'a voice that takes the sound for a while',
          hold([SoundKind.voiceMessage], stance: SoundStance.takeBriefly),
          const AndroidSoundSetup(focus: AndroidSoundFocus.gainTransient),
        ),
        (
          'the newest says what is heard',
          hold([SoundKind.music, SoundKind.roundMessage]),
          const AndroidSoundSetup(focus: AndroidSoundFocus.gain),
        ),
        (
          'a voice at the ear sounds as a call does',
          hold([SoundKind.voiceMessage], output: earpiece),
          const AndroidSoundSetup(
            focus: AndroidSoundFocus.gain,
            usage: AndroidSoundUsage.voiceCommunication,
            devices: [AndroidSoundDevice.earpiece],
          ),
        ),
        (
          'a recording with the headset, when one is there',
          hold([SoundKind.voiceRecording], input: const SoundInput.headset()),
          const AndroidSoundSetup(
            focus: AndroidSoundFocus.gain,
            devices: [AndroidSoundDevice.headset],
          ),
        ),
        (
          'a recording started at the ear does not sound there',
          hold(
            [SoundKind.voiceRecording],
            output: earpiece,
            input: const SoundInput.system(),
          ),
          const AndroidSoundSetup(focus: AndroidSoundFocus.gain),
        ),
        (
          'a call at the ear',
          hold(
            [SoundKind.call],
            stance: SoundStance.takeBriefly,
            output: earpiece,
            input: const SoundInput.headset(),
          ),
          const AndroidSoundSetup(
            focus: AndroidSoundFocus.gainTransient,
            usage: AndroidSoundUsage.voiceCommunication,
            devices: [AndroidSoundDevice.headset, AndroidSoundDevice.earpiece],
          ),
        ),
        (
          'a call in the loudspeaker',
          hold(
            [SoundKind.call],
            stance: SoundStance.takeBriefly,
            input: const SoundInput.headset(),
          ),
          const AndroidSoundSetup(
            focus: AndroidSoundFocus.gainTransient,
            usage: AndroidSoundUsage.voiceCommunication,
            devices: [AndroidSoundDevice.headset, AndroidSoundDevice.speaker],
          ),
        ),
        (
          'a device of its own',
          hold([
            SoundKind.voiceMessage,
          ], output: const SoundOutput.device('12')),
          const AndroidSoundSetup(
            focus: AndroidSoundFocus.gain,
            deviceId: '12',
          ),
        ),
      ]) {
    test(name, () => expect(AndroidSoundSetup.of(decision), setup));
  }

  test('a copy changes what it is told', () {
    const setup = AndroidSoundSetup(devices: [AndroidSoundDevice.earpiece]);
    expect(setup.copyWith(), setup);
    expect(setup.copyWith().hashCode, setup.hashCode);
    const other = AndroidSoundSetup(
      focus: AndroidSoundFocus.gain,
      usage: AndroidSoundUsage.voiceCommunication,
      content: AndroidSoundContent.music,
      devices: [AndroidSoundDevice.speaker],
      deviceId: '3',
    );
    expect(
      setup.copyWith(
        focus: AndroidSoundFocus.gain,
        usage: AndroidSoundUsage.voiceCommunication,
        content: AndroidSoundContent.music,
        devices: const [AndroidSoundDevice.speaker],
        deviceId: '3',
      ),
      other,
    );
    expect(setup, isNot(other));
  });
}
