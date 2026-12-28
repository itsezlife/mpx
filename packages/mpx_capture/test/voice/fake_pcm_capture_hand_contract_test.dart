import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/testing.dart';
import 'package:mpx_core/mpx_core.dart';

void main() {
  group('FakePcmCaptureHand', () {
    PcmCaptureHandContract.run(() {
      final hand = FakePcmCaptureHand();
      return PcmCaptureHandHarness(
        hand: hand,
        elapse: () async {
          hand.speak(const Duration(milliseconds: 300));
          await pumpEventQueue();
        },
        denied: FakePcmCaptureHand(permission: MicrophonePermission.denied),
        loseDevice: hand.loseDevice,
      );
    });

    test('the user is asked once', () async {
      final hand = FakePcmCaptureHand(
        permission: MicrophonePermission.undecided,
      );
      expect(await hand.access(), MicrophonePermission.undecided);
      expect(await hand.requestAccess(), MicrophonePermission.granted);
      await hand.requestAccess();
      expect(hand.asked, 1);
    });

    test('a chosen microphone opens, else the default one', () async {
      final hand = FakePcmCaptureHand();
      for (final (input, id) in const [
        (SoundInput.device('headset'), 'headset'),
        (SoundInput.device('gone'), 'built-in'),
        (SoundInput.system(), 'built-in'),
      ]) {
        final feed = await hand.open(input: input);
        expect(feed.device.id, id);
        await feed.close();
      }
    });
  });
}
