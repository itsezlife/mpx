import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/testing.dart';

void main() {
  group('FakeVoiceRecorder', () {
    VoiceRecorderContract.run(() {
      final recorder = FakeVoiceRecorder();
      return VoiceRecorderHarness(
        recorder: recorder,
        outputDirectory: '/fake',
        record: (time) async => recorder.last.record(time),
        exists: recorder.files.contains,
        refuse: (reason) => recorder.failNext = CaptureRefused(reason),
        deny: () => recorder.permission = MicrophonePermission.denied,
        loseSound: () => recorder.last.interrupt(),
        loseDevice: () => recorder.last.interrupt(VoicePause.deviceLost),
      );
    });

    test('a test can hold the microphone back', () async {
      final recorder = FakeVoiceRecorder(startsByItself: false);
      final recording = recorder.start(outputPath: 'a');
      await pumpEventQueue();
      expect(recording.state.value.phase, VoiceRecordingPhase.starting);
      recording.open();
      await recording.started;
      expect(recording.state.value.phase, VoiceRecordingPhase.recording);
    });
  });
}
