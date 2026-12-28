import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/src/sound/device/sound_device_layer_vm.dart';
import 'package:mpx_core/testing.dart';

const _headphones = SoundDevice(id: 'headphones', name: 'Headphones');

void main() {
  group('over the fake', () {
    SoundHandsContract.run(() {
      final layer = FakeSoundDeviceLayer()
        ..outputs = [
          const SoundDevice(id: 'speakers', name: 'Speakers', isDefault: true),
          _headphones,
        ];
      return SoundHandsHarness(
        hands: DesktopSoundHands(layer),
        events: const {SoundSystemEvent.outputGone},
        begin: (_) => layer.lose(SoundDeviceKind.output),
        refuseNext: () => layer.refusals = 1,
      );
    });
  });

  group('over the native layer', () {
    SoundHandsContract.run(() {
      final layer =
          SoundDeviceLayer.open(isSilent: true)! as SoundDeviceLayer$VM;
      return SoundHandsHarness(
        hands: DesktopSoundHands(layer),
        events: const {SoundSystemEvent.outputGone},
        begin: (_) => layer.lose(SoundDeviceKind.output),
      );
    });
  });

  group("with the desktop's preset", () {
    late FakeSoundDeviceLayer layer;
    late PolicySoundArbiter arbiter;
    late SoundInputs inputs;

    setUp(() {
      layer = FakeSoundDeviceLayer()..outputs.add(_headphones);
      inputs = const SoundInputs();
      arbiter = PolicySoundArbiter(
        policy: SoundPolicies.desktop,
        hands: DesktopSoundHands(layer),
        readInputs: () => inputs,
      );
    });
    tearDown(() => arbiter.dispose());

    test('the chosen output is used, at once when chosen anew', () async {
      arbiter.file(const SoundClaim(SoundKind.music));
      await pumpEventQueue();
      expect(layer.openedOutputs, ['speakers']);
      inputs = const SoundInputs(outputDevice: 'headphones');
      arbiter.inputsChanged();
      await pumpEventQueue();
      expect(layer.openedOutputs, ['speakers', 'headphones']);
    });

    test('an unplugged output goes on in the default one', () async {
      inputs = const SoundInputs(outputDevice: 'headphones');
      final music = arbiter.file(const SoundClaim(SoundKind.music));
      await pumpEventQueue();
      layer.lose(SoundDeviceKind.output);
      await pumpEventQueue();
      expect(layer.openedOutputs, ['headphones', 'speakers']);
      expect(music.verdict, const SoundVerdict.goOn());
      expect(layer.isOutputOpen, isTrue);
    });

    test('no output at all is a refused claim', () async {
      layer.outputs = [];
      final music = arbiter.file(const SoundClaim(SoundKind.music));
      await pumpEventQueue();
      expect(
        music.verdict,
        const SoundVerdict.refused(SoundRefusal.activationFailed),
      );
    });

    test('a recording opens no output and names the microphone', () async {
      layer.inputs.add(const SoundDevice(id: 'headset', name: 'Headset'));
      inputs = const SoundInputs(inputDevice: 'headset');
      arbiter.file(const SoundClaim(SoundKind.voiceRecording));
      await pumpEventQueue();
      expect(layer.openedOutputs, isEmpty);
      await layer.record();
      expect(layer.openedInputs, ['headset']);
    });
  });
}
