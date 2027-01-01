@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_speech/mpx_speech.dart';

import '../support/folder_model_source.dart';

/// The recogniser with the library and its models, over the synthetic voices of
/// `tinyasr`'s tests. The models are where `TINYASR_TEST_MODELS` says; that
/// package's `tool/fetch_models.dart` downloads them.
void main() {
  final folder = Platform.environment['TINYASR_TEST_MODELS'];
  final skip = folder == null
      ? 'no models: TINYASR_TEST_MODELS names no folder'
      : null;
  const ru = SpokenLanguage('ru');

  group('with the library and its models', () {
    late Directory here;
    late SpeechEngine engine;
    late SpeechModelStore models;
    late DeviceClipRecogniser recogniser;

    Future<void> start() async {
      here = await Directory.systemTemp.createTemp('mpx_speech');
      models = SpeechModelStore(
        storage: SpeechModelStorage(here.path),
        source: FolderModelSource(folder!),
      );
      engine = SpeechEngine(
        // The same effort on every machine: with the narrow beam of a small
        // one the library loses the shortest of these voices.
        policy: SpeechEnginePolicy.desktop.copyWith(smallBelowCores: 0),
        discard: (file) => models.discard(file),
      );
      recogniser = DeviceClipRecogniser(
        engine: engine,
        models: models,
        codec: FakeOggOpusCodec(),
        candidates: () => const [SpokenLanguage('en')],
      );
    }

    Future<void> stop() async {
      await recogniser.dispose();
      await engine.dispose();
      models.dispose();
      await here.delete(recursive: true);
    }

    /// A voice as a file of 48 kHz.
    Future<Uint8List> voice(String name) async {
      final file = await File('../tinyasr/test/files/$name.s16').readAsBytes();
      final data = ByteData.sublistView(file);
      return FakeOggOpusCodec.fileOf(
        Float32List.fromList([
          for (var at = 0; at + 1 < file.length; at += 2)
            for (var i = 0; i < 3; i++)
              data.getInt16(at, Endian.little) / 32768,
        ]),
      );
    }

    ClipRecogniserContract.run(() async {
      await start();
      return ClipRecogniserHarness(
        recogniser: recogniser,
        spoken: await voice('two_sentences'),
        silent: FakeOggOpusCodec.fileOf(Float32List(2 * 48000)),
        language: ru,
        unheardMimeType: 'video/mp4',
        settle: () => Future.delayed(const Duration(seconds: 1)),
        dispose: stop,
      );
    });

    test('words are where they are said, and the first is not lost', () async {
      await start();
      addTearDown(stop);
      SpokenClip clip(String name) => SpokenClip(
        key: name,
        mimeType: 'audio/ogg',
        open: () async => ClipFile.bytes(await voice(name)),
      );
      final long = await recogniser.hear(clip('two_sentences')).last;
      final text = (long as ClipHearing$Heard).speech.text;
      expect(text.text, contains('документы'));
      expect(text.words.first.start, lessThan(const Duration(seconds: 1)));
      expect(text.words.last.end.inMilliseconds, inInclusiveRange(5000, 9000));
      final short = await recogniser.hear(clip('privet'), language: ru).last;
      expect(
        (short as ClipHearing$Heard).speech.text.text.toLowerCase(),
        contains('привет'),
      );
    });
  }, skip: skip);
}
