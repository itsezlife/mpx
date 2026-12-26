/// A voice in a page from the microphone to the file: the worklet, and the
/// real codec in its worker. No package's own tests have both.
///
/// Run with `CHROME_EXECUTABLE=$PWD/../tool/chrome.sh flutter test
/// --platform chrome test/web_test.dart`.
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
// Not in testing.dart: it is for a browser only.
// ignore: implementation_imports
import 'package:mpx_capture/src/testing/page_microphone.dart';
import 'package:mpx_capture/testing.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_opus/mpx_opus.dart';
import 'package:web/web.dart' as web;

void main() {
  late PageMicrophone page;
  setUpAll(PageMicrophone.probe);
  setUp(() => page = PageMicrophone());
  tearDown(() => page.restore());

  final codec = LibopusCodec(
    web: LibopusWebFiles(
      worker: Uri(path: '/packages/mpx_opus/assets/mpx_opus_worker.js'),
      module: Uri(path: '/packages/mpx_opus/assets/mpx_opus.wasm'),
    ),
  );

  CodecVoiceRecorder create(FakeSoundArbiter arbiter) => CodecVoiceRecorder(
    hand: PageMicrophone.hand(),
    codec: codec,
    arbiter: arbiter,
    policy: VoiceRecordPolicy.web.copyWith(startDelay: Duration.zero),
  );

  VoiceRecorderContract.run(() {
    final arbiter = FakeSoundArbiter();
    return VoiceRecorderHarness(
      recorder: create(arbiter),
      outputDirectory: 'voices',
      tolerance: const Duration(milliseconds: 190),
      record: Future.delayed,
      exists: PageMicrophone.exists,
      refuse: (reason) => arbiter.refuseNext = reason,
      deny: () => page.access = 'denied',
      loseSound: () => arbiter.last.give(const SoundVerdict.pause()),
      loseDevice: () => page.unplug(),
    );
  });

  test('a voice is encoded off the thread of the page, and is heard', () async {
    final worker =
        (globalContext['Worker']! as JSObject)['prototype']! as JSObject;
    final post = worker['postMessage']! as JSFunction;
    addTearDown(() => worker['postMessage'] = post);
    final calls = <String>[];
    var sent = 0;
    worker['postMessage'] = ((JSObject self, JSObject message, JSAny moved) {
      calls.add((message['call']! as JSString).toDart);
      if (message['samples'] case final samples?) {
        sent += (samples as JSFloat32Array).toDart.length;
      }
      return post.callAsFunction(self, message, moved);
    }).toJSCaptureThis;

    final recording = create(FakeSoundArbiter()).start(outputPath: 'voice.ogg');
    await recording.started;
    await Future<void>.delayed(const Duration(milliseconds: 1300));
    final output = await recording.stop();

    // Every sample went to a worker, in the message that asks for its encoding.
    expect(calls, containsAll(['startEncoder', 'add', 'finish']));
    expect(
      sent / OggOpusCodec.sampleRate,
      closeTo(output.duration.inMilliseconds / 1000, .1),
    );

    final answer = await web.window.fetch(output.path.toJS).toDart;
    final file = (await answer.arrayBuffer().toDart).toDart.asUint8List();
    final decoder = await codec.openDecoder(file);
    final samples = await decoder.read(decoder.length);
    await decoder.close();
    expect(
      samples.fold<double>(0, (peak, s) => s.abs() > peak ? s.abs() : peak),
      greaterThan(.01),
    );
  });
}
