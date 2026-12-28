import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart'
    show VideoFrameReaderContract, VideoFrameReaderHarness;
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

const _clip = MediaKey.remote('clip');
const _broken = MediaKey.remote('broken');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  VideoFrameReaderContract.run(() {
    final backend = FakePlayerBackend(unplayable: {_broken});
    final pool = PlayerPool(backend: backend);
    addTearDown(pool.dispose);
    final reader = pool.openFrames(_clip);
    return VideoFrameReaderHarness(
      reader: reader,
      size: const MediaDimensions(1280, 720),
      duration: backend.duration,
      frameDuration: const Duration(milliseconds: 40),
      release: reader.release,
      unreadable: pool.openFrames(_broken),
    );
  });

  test('frames take no engine and no lease', () async {
    final backend = FakePlayerBackend();
    final pool = PlayerPool(backend: backend);
    final reader = pool.openFrames(_clip);
    addTearDown(reader.release);
    (await reader.frameAt(Duration.zero, maxSide: 64))!.dispose();

    expect(pool.engineCount, 0);
    expect(backend.created, isEmpty);

    pool.dispose();
    expect(() => pool.openFrames(_clip), throwsStateError);
  });
}
