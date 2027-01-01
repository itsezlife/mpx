@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_speech/mpx_speech.dart';
import 'package:mpx_speech/src/engine/environment_specific/speech_processor_vm.dart';

void main() {
  test('this computer has cores, and its fast ones are among them', () {
    final processor = SpeechProcessor.current;
    expect(processor.cores, inInclusiveRange(1, Platform.numberOfProcessors));
    expect(
      processor.performanceCores ?? 1,
      inInclusiveRange(1, processor.cores),
    );
    if (Platform.isMacOS) {
      expect(processor.performanceCores, isNotNull);
      expect(processor.isSlow, isFalse);
    }
  });

  test('two sockets of two cores with two threads each', () {
    final text = [
      for (final socket in [0, 0, 0, 0, 1, 1, 1, 1])
        'processor\t: 0\nphysical id\t: $socket\ncpu cores\t: 2\n',
    ].join('\n');
    expect(CpuInfo$VM.read(text), (cores: 4, isSlow: false));
  });

  test('an ARM processor is slow without dot products', () {
    const features = 'processor : 0\nFeatures\t: fp asimd aes';
    expect(CpuInfo$VM.read(features), (cores: null, isSlow: true));
    expect(CpuInfo$VM.read('$features asimddp'), (cores: null, isSlow: false));
    expect(CpuInfo$VM.read(''), (cores: null, isSlow: false));
  });
}
