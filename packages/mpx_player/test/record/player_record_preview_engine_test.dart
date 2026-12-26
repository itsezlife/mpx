import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

RecordedTake _take(String path, [RecordKind kind = RecordKind.round]) =>
    RecordedTake(path: path, kind: kind, duration: const Duration(seconds: 3));

MediaKey _keyOf(RecordedTake take) => MediaKey.external(take.path);

FakePlayerBackend _backend({bool autoFirstFrame = true}) => FakePlayerBackend(
  duration: const Duration(seconds: 3),
  videoSize: const Size(400, 400),
  unplayable: {_keyOf(_take('/broken'))},
  autoFirstFrame: autoFirstFrame,
);

void main() {
  for (final kind in RecordKind.values) {
    group('PlayerRecordPreviewEngine, a ${kind.name}', () {
      RecordPreviewEngineContract.run(() {
        final backend = _backend();
        return RecordPreviewEngineHarness(
          engine: PlayerRecordPreviewEngine(
            backend: backend,
            keyOf: _keyOf,
            interval: const Duration(milliseconds: 1),
          ),
          take: _take('/take', kind),
          broken: _take('/broken', kind),
          pass: (time) async {
            for (final engine in backend.live) {
              engine.advance(time);
            }
            await Future<void>.delayed(const Duration(milliseconds: 4));
          },
        );
      });
    });
  }

  test('the picture is there with its first frame, not before', () async {
    final backend = _backend(autoFirstFrame: false);
    final track = PlayerRecordPreviewEngine(
      backend: backend,
      keyOf: _keyOf,
    ).open(_take('/take'));
    addTearDown(track.close);
    await pumpEventQueue();
    expect(track.state.value.picture, isNull);
    final engine = backend.created.single..renderFirstFrame();
    expect(
      track.state.value.picture,
      RecordPicture(
        textureId: engine.state.value.textureId!,
        size: const MediaDimensions(400, 400),
      ),
    );
  });

  test('a fade is made by the player', () {
    final backend = _backend();
    PlayerRecordPreviewEngine(backend: backend, keyOf: _keyOf)
        .open(_take('/take'))
        .setVolume(0.05, fade: const Duration(milliseconds: 500));

    final engine = backend.created.single;
    expect(engine.state.value.volume, 0.05);
    expect(engine.volumeOver, const Duration(milliseconds: 500));
  });

  test('asks for nothing of the platform, and is gone once closed', () async {
    final backend = _backend();
    final track = PlayerRecordPreviewEngine(
      backend: backend,
      keyOf: _keyOf,
    ).open(_take('/take'))..play();
    await pumpEventQueue();
    expect(backend.created.single.state.value.playing, isTrue);
    expect(backend.arbiter.handles, isEmpty);
    await track.close();
    expect(backend.live, isEmpty);
  });
}
