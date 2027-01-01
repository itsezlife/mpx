import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

/// A recogniser as the device has one: it reads the sound itself, in pieces.
final class _DeviceRecogniser implements ClipRecogniser {
  const _DeviceRecogniser(this.sounds);

  final ClipSounds sounds;

  @override
  Listenable get refusals => const _Never();

  @override
  SpeechFailure? refusalOf(SpokenClip clip) => sounds.supports(clip.mimeType)
      ? null
      : const SpeechFailure.soundNotSupported();

  @override
  Stream<ClipHearing> hear(SpokenClip clip, {SpokenLanguage? language}) async* {
    if (refusalOf(clip) case final reason?) {
      yield ClipHearing.failed(reason);
      return;
    }
    yield const ClipHearing.hearing();
    ClipFile? file;
    ClipSound? sound;
    var loudest = 0.0;
    SpeechFailure? failure;
    try {
      file = await clip.open();
      sound = await sounds.open(file, mimeType: clip.mimeType);
      while (true) {
        final piece = await sound.read(1024);
        if (piece.isEmpty) break;
        for (final sample in piece) {
          if (sample > loudest) loudest = sample;
        }
      }
    } on ClipSoundFailed {
      failure = const SpeechFailure.soundNotSupported();
    } on Object {
      failure = const SpeechFailure.unreachable();
    } finally {
      await sound?.close();
      await file?.release();
    }
    if (loudest == 0) failure ??= const SpeechFailure.noSpeech();
    yield failure != null
        ? ClipHearing.failed(failure)
        : ClipHearing.heard(
            HeardClip(
              text: RecordDictationContract.wordsOf('one two'),
              language: language ?? const SpokenLanguage('en'),
              writer: const SpeechWriter(
                place: SpeechPlace.device,
                name: 'model-1',
              ),
            ),
          );
  }
}

/// A recogniser as a service has one: the file goes away as it is, and a text
/// without times comes back.
final class _ServerRecogniser implements ClipRecogniser {
  const _ServerRecogniser(this.transcribe);

  final Future<String> Function(Uint8List file, String? language) transcribe;

  @override
  Listenable get refusals => const _Never();

  @override
  SpeechFailure? refusalOf(SpokenClip clip) => null;

  @override
  Stream<ClipHearing> hear(SpokenClip clip, {SpokenLanguage? language}) async* {
    yield const ClipHearing.waiting();
    String? text;
    ClipFile? file;
    try {
      file = await clip.open();
      text = await transcribe(await file.read(), language?.tag);
    } on Object {
      text = null;
    } finally {
      await file?.release();
    }
    yield switch (text) {
      null => const ClipHearing.failed(SpeechFailure.unreachable()),
      '' => const ClipHearing.failed(SpeechFailure.noSpeech()),
      _ => ClipHearing.heard(
        HeardClip(
          text: SpokenText.untimed(text),
          writer: const SpeechWriter(place: SpeechPlace.server, name: 'asr'),
        ),
      ),
    };
  }
}

/// Never tells anything.
final class _Never implements Listenable {
  const _Never();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

/// The sound of a file is its bytes.
final class _ByteSounds implements ClipSounds {
  @override
  bool supports(String mimeType) => mimeType == 'audio/ogg';

  @override
  Future<ClipSound> open(ClipFile file, {required String mimeType}) async {
    final bytes = await file.read();
    return FakeClipSounds(
      samples: Float32List.fromList([for (final byte in bytes) byte / 255]),
      mimeTypes: {mimeType},
    ).open(ClipFile.bytes(Uint8List(1)), mimeType: mimeType);
  }
}

void main() {
  final spoken = Uint8List.fromList([1, 2, 3]);
  final silent = Uint8List(3);

  group('FakeClipRecogniser', () {
    ClipRecogniserContract.run(
      () => ClipRecogniserHarness(
        recogniser: FakeClipRecogniser(),
        spoken: spoken,
        silent: Uint8List(0),
      ),
    );

    test('a test tells what it hears', () async {
      final recogniser = FakeClipRecogniser(holds: true);
      final events = <ClipHearing>[];
      final file = ClipFile.bytes(spoken);
      final done = recogniser
          .hear(
            SpokenClip(key: 1, mimeType: 'audio/ogg', open: () async => file),
          )
          .forEach(events.add);
      await pumpEventQueue();
      const downloading = ClipHearing.downloading(
        SpeechDownload(received: 1, total: 4),
        language: SpokenLanguage('en'),
      );
      await recogniser.last.tell(downloading);
      await recogniser.last.tell(
        const ClipHearing.failed(SpeechFailure.tooLong(Duration(minutes: 20))),
      );
      await done;
      expect(events, [
        const ClipHearing.waiting(),
        downloading,
        const ClipHearing.failed(SpeechFailure.tooLong(Duration(minutes: 20))),
      ]);
      expect(file.isReleased, isTrue);
    });

    test('tells when a refusal changes', () {
      final recogniser = FakeClipRecogniser();
      var told = 0;
      recogniser.refusals.addListener(() => told++);
      recogniser.refusal = const SpeechFailure.unavailable();
      expect(told, 1);
    });
  });

  group('a recogniser on the device', () {
    ClipRecogniserContract.run(
      () => ClipRecogniserHarness(
        recogniser: _DeviceRecogniser(_ByteSounds()),
        spoken: spoken,
        silent: silent,
        unheardMimeType: 'video/mp4',
      ),
    );
  });

  group('a recogniser on a server', () {
    ClipRecogniserContract.run(
      () => ClipRecogniserHarness(
        recogniser: _ServerRecogniser(
          (file, _) async => file.every((byte) => byte == 0) ? '' : 'one two',
        ),
        spoken: spoken,
        silent: silent,
      ),
    );
  });

  for (final channels in [1, 2]) {
    group('FakeClipSounds, $channels channels', () {
      ClipSoundsContract.run(
        () => ClipSoundsHarness(
          sounds: FakeClipSounds(channels: channels),
          clip: () => ClipFile.bytes(spoken),
          broken: () => ClipFile.bytes(Uint8List(0)),
          length: const Duration(milliseconds: 200) ~/ channels,
        ),
      );
    });
  }

  group('FakeClipSounds, unsupported', () {
    ClipSoundsContract.run(
      () => ClipSoundsHarness(
        sounds: FakeClipSounds(mimeTypes: const {}),
        clip: () => ClipFile.bytes(spoken),
        broken: () => ClipFile.bytes(Uint8List(0)),
      ),
    );
  });

  group('FakeSpeechModels', () {
    SpeechModelsContract.run(() {
      final models = FakeSpeechModels();
      return SpeechModelsHarness(
        models: models,
        arrive: ({required all}) => models.arrive(all ? null : 100),
        fail: models.fail,
        offerUpdates: models.offerUpdates,
      );
    });
  });
}
