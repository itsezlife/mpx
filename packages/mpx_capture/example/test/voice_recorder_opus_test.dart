import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/testing.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_opus/mpx_opus.dart';

import '../../../mpx_opus/test/ogg_pages.dart';

const int _second = OggOpusCodec.sampleRate;

/// A join falls between packets: up to two of them more.
const Duration _slack = Duration(milliseconds: 40);

/// The voice recorder over the real codec, with a microphone a test speaks
/// into: the package's own tests run it over the fake codec, whose files are
/// plain samples.
final class _Rig {
  final Directory directory = Directory.systemTemp.createTempSync('mpx_opus_');
  final FakePcmCaptureHand hand = FakePcmCaptureHand();
  final FakeSoundArbiter arbiter = FakeSoundArbiter();
  final OggOpusCodec codec = LibopusCodec();
  late final CodecVoiceRecorder recorder = CodecVoiceRecorder(
    hand: hand,
    codec: codec,
    arbiter: arbiter,
    policy: VoiceRecordPolicy.ios,
  );
  int _files = 0;

  String nextPath() => '${directory.path}/take-${_files++}.ogg';

  Future<void> settle() async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await pumpEventQueue();
  }

  /// Records [sound], in blocks as a microphone gives them, after [onto].
  Future<VoiceOutput> record(Float32List sound, {RecordedTake? onto}) async {
    final recording = recorder.start(outputPath: nextPath(), onto: onto);
    await recording.started;
    for (var at = 0; at < sound.length; at += 960) {
      hand.give(
        Float32List.sublistView(sound, at, math.min(at + 960, sound.length)),
      );
    }
    await settle();
    return recording.stop();
  }

  Future<Float32List> heard(String path) async {
    final decoder = await codec.openDecoder(File(path).readAsBytesSync());
    final samples = await decoder.read(decoder.length);
    await decoder.close();
    return samples;
  }

  void dispose() => directory.deleteSync(recursive: true);
}

RecordedTake _takeOf(VoiceOutput output, {RecordTrim? trim}) => RecordedTake(
  path: output.path,
  kind: RecordKind.voice,
  duration: output.duration,
  waveform: output.waveform.peaks,
  trim: trim,
);

/// A tone of [pitch] radians a sample.
Float32List _tone(double seconds, double pitch, {double loudness = .5}) =>
    Float32List.fromList([
      for (var i = 0; i < seconds * _second; i++)
        loudness * math.sin(i * pitch),
    ]);

/// The pitch of [sound] around the second [at], from its passes through zero.
double _pitchAt(Float32List sound, double at) {
  const window = 9600;
  final from = (at * _second).round() - window ~/ 2;
  var passes = 0;
  for (var i = from + 1; i < from + window; i++) {
    if ((sound[i] >= 0) != (sound[i - 1] >= 0)) passes++;
  }
  return passes * math.pi / window;
}

void main() {
  group('over libopus', () {
    VoiceRecorderContract.run(() {
      final rig = _Rig();
      return VoiceRecorderHarness(
        recorder: rig.recorder,
        outputDirectory: rig.directory.path,
        tolerance: _slack,
        record: (time) async {
          rig.hand.speak(time, loudness: .5);
          await rig.settle();
        },
        exists: (path) => File(path).existsSync(),
        refuse: (reason) => rig.arbiter.refuseNext = reason,
        deny: () => rig.hand.permission = MicrophonePermission.denied,
        loseSound: () => rig.arbiter.last.give(const SoundVerdict.pause()),
        loseDevice: rig.hand.loseDevice,
        dispose: rig.dispose,
      );
    });
  });

  test('a cut take is its kept part, to the sample', () async {
    final rig = _Rig();
    addTearDown(rig.dispose);
    final whole = await rig.record(
      Float32List.fromList([
        ..._tone(1, .05),
        ..._tone(1, .1),
        ..._tone(1, .2),
      ]),
    );
    final cut = await rig.recorder.cut(
      _takeOf(
        whole,
        trim: const RecordTrim(
          Duration(milliseconds: 500),
          Duration(milliseconds: 2500),
        ),
      ),
      outputPath: rig.nextPath(),
    );
    expect(cut.duration, const Duration(seconds: 2));
    expect(cut.size, File(cut.path).lengthSync());
    final sound = await rig.heard(cut.path);
    expect(sound, hasLength(_second * 2));
    expect(_pitchAt(sound, .25), closeTo(.05, .002));
    expect(_pitchAt(sound, 1), closeTo(.1, .002));
    expect(_pitchAt(sound, 1.75), closeTo(.2, .002));
    expect(
      cut.waveform,
      await rig.codec.waveformOf(File(cut.path).readAsBytesSync()),
    );
  });

  test('a cut take is the packets of its kept part, byte for byte', () async {
    final rig = _Rig();
    addTearDown(rig.dispose);
    final whole = await rig.record(
      Float32List.fromList([
        ..._tone(1, .05),
        ..._tone(1, .1),
        ..._tone(1, .2),
      ]),
    );
    const start = Duration(milliseconds: 1230);
    const end = Duration(milliseconds: 2170);
    final cut = await rig.recorder.cut(
      _takeOf(whole, trim: const RecordTrim(start, end)),
      outputPath: rig.nextPath(),
    );
    List<Uint8List> packetsOf(String path) => [
      // After the head and the tags.
      for (final page in OggPage.read(File(path).readAsBytesSync()).skip(2))
        ...page.packets,
    ];
    final all = packetsOf(whole.path);
    final kept = packetsOf(cut.path);
    const packet = OggOpusCodec.packetLength;
    int packetAt(Duration time) =>
        time.inMicroseconds *
        _second ~/
        Duration.microsecondsPerSecond ~/
        packet;
    final from = List.generate(
      all.length - kept.length + 1,
      (i) => i,
    ).singleWhere((i) => listEquals(all[i], kept.first));
    for (final (i, bytes) in kept.indexed) {
      expect(bytes, all[from + i], reason: 'packet $i');
    }
    // No more than the kept part, and what a decoder hears before it.
    expect(from, lessThanOrEqualTo(packetAt(start)));
    expect(from, greaterThanOrEqualTo(packetAt(start) - 5));
    expect(from + kept.length, greaterThan(packetAt(end)));
    expect(from + kept.length, lessThanOrEqualTo(packetAt(end) + 2));
  });

  test('a take goes on after its kept part, twice', () async {
    final rig = _Rig();
    addTearDown(rig.dispose);
    final first = await rig.record(
      Float32List.fromList([..._tone(1, .05), ..._tone(1, .1)]),
    );
    final second = await rig.record(
      _tone(1, .2),
      onto: _takeOf(
        first,
        trim: const RecordTrim(
          Duration(milliseconds: 500),
          Duration(seconds: 2),
        ),
      ),
    );
    final third = await rig.record(_tone(1, .3), onto: _takeOf(second));

    for (final (output, parts) in [(second, 1), (third, 2)]) {
      final sound = await rig.heard(output.path);
      expect(
        output.duration.inMilliseconds,
        sound.length * 1000 ~/ _second,
        reason: 'the length it says is the length it has',
      );
      expect(
        output.duration,
        greaterThanOrEqualTo(Duration(milliseconds: 1500 + 1000 * parts)),
      );
      expect(
        output.duration,
        lessThan(Duration(milliseconds: 1500 + 1000 * parts) + _slack * parts),
      );
      expect(_pitchAt(sound, .25), closeTo(.05, .002));
      expect(_pitchAt(sound, 1), closeTo(.1, .002));
      expect(_pitchAt(sound, 2), closeTo(.2, .002));
      if (parts == 2) expect(_pitchAt(sound, 3.1), closeTo(.3, .002));
      // The waveform was made while it recorded, not from the file.
      final read = await rig.codec.waveformOf(
        File(output.path).readAsBytesSync(),
      );
      var apart = 0;
      for (final (i, peak) in read.peaks.indexed) {
        if ((peak - output.waveform.peaks[i]).abs() > 2) apart++;
      }
      expect(apart, lessThanOrEqualTo(3), reason: 'peaks more than 2 apart');
    }
  });
}
