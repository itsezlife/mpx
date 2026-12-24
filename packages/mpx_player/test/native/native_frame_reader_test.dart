// The generated host API's own fields carry the generator's names.
// ignore_for_file: non_constant_identifier_names
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart'
    show
        RecordingDiagnostics,
        VideoFrameReaderContract,
        VideoFrameReaderHarness,
        isMpxEvent;
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/native.dart';
import 'package:mpx_player/src/native/player_messages.g.dart';

import 'simulated_host.dart';

const _clip = MediaKey.remote('clip');
const _broken = MediaKey.remote('broken');
const _stream = MediaKey.remote('stream');

PlayerSource _sourceOf(String id) => PlayerSource(
  RangedRequest(
    url: Uri.parse('https://cdn.example/$id'),
    cacheKey: BytesCacheKey(id),
  ),
);

/// The platform side: a 20 s, 64 x 36 clip of 25 frames a second.
final class _SimulatedFrames implements PlayerFrameHostApi {
  final Map<int, NativePlayerSource> open = {};
  final List<NativeFrameRequest> reads = [];
  final List<String> calls = [];

  /// Whether reads wait for a cancel or a close, as on missing bytes.
  bool hold = false;
  Completer<NativeFrame?>? _held;
  int _nextId = 1;

  static const int _frameUs = 40000;
  static const int _durationUs = 20 * 1000 * 1000;

  @override
  BinaryMessenger? get pigeonVar_binaryMessenger => null;

  @override
  String get pigeonVar_messageChannelSuffix => '';

  @override
  Future<int> openFrames(NativePlayerSource source) async {
    final id = _nextId++;
    open[id] = source;
    calls.add('open ${source.cacheKey}');
    return id;
  }

  @override
  Future<NativeFrame?> readFrame(NativeFrameRequest request) async {
    reads.add(request);
    if (open[request.readerId]?.cacheKey == 'broken') {
      throw PlatformException(code: 'unreadable', message: 'no video');
    }
    if (hold) return (_held = Completer()).future;
    final asked = math.min(request.positionUs, _durationUs - 1);
    final side = math.min(request.maxSide ?? 64, 64);
    final height = side * 36 ~/ 64;
    return NativeFrame(
      positionUs: asked ~/ _frameUs * _frameUs,
      width: side,
      height: height,
      rgba: Uint8List(side * height * 4),
    );
  }

  @override
  Future<void> cancelFrame(int readerId) async {
    calls.add('cancel $readerId');
    _held?.complete();
    _held = null;
  }

  @override
  Future<void> closeFrames(int readerId) async {
    calls.add('close $readerId');
    open.remove(readerId);
    _held?.complete();
    _held = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _SimulatedFrames host;
  late List<String> withdrawn;
  late NativePlayerBackend backend;
  var sources = <MediaKey, List<PlayerSource>>{};

  setUp(() {
    host = _SimulatedFrames();
    withdrawn = [];
    sources = {
      _clip: [_sourceOf('clip')],
      _broken: [_sourceOf('broken')],
      _stream: [
        PlayerSource.hls(_sourceOf('list').request),
        _sourceOf('fallback'),
      ],
    };
    final players = SimulatedHost();
    backend = NativePlayerBackend.over(
      host: players,
      frameHost: host,
      publish: (request) async =>
          () async => withdrawn.add(request.cacheKey.value),
      readerApi: 0x1000,
      sourcesOf: (key) => sources[key] ?? const [],
      receive: false,
    );
    players.receiver = backend.receiver;
  });
  tearDown(() => backend.dispose());

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  VideoFrameReaderContract.run(() {
    final reader = backend.openFrames(_clip);
    return VideoFrameReaderHarness(
      reader: reader,
      size: const MediaDimensions(64, 36),
      duration: const Duration(seconds: 20),
      frameDuration: const Duration(milliseconds: 40),
      release: reader.release,
      unreadable: backend.openFrames(_broken),
    );
  });

  test('opens the source once, at the first request, and closes it on '
      'release', () async {
    final reader = backend.openFrames(_clip);
    await settle();
    expect(host.calls, isEmpty);

    (await reader.frameAt(Duration.zero))!.dispose();
    (await reader.frameAt(const Duration(seconds: 1)))!.dispose();
    expect(host.calls, ['open clip']);
    expect(withdrawn, isEmpty);

    reader
      ..release()
      ..release();
    await settle();
    expect(host.calls, ['open clip', 'close 1']);
    expect(withdrawn, ['clip']);
  });

  test('a cancel wakes the read that runs; a request that waits never '
      'reaches the platform', () async {
    host.hold = true;
    final reader = backend.openFrames(_clip);
    final running = CancellationToken();
    final waiting = CancellationToken();
    final first = reader.frameAt(Duration.zero, cancellation: running);
    final second = reader.frameAt(Duration.zero, cancellation: waiting);
    await settle();
    await settle();
    expect(host.reads, hasLength(1));

    waiting.cancel();
    running.cancel();
    expect(await first, isNull);
    expect(await second, isNull);
    await settle();

    expect(host.calls, ['open clip', 'cancel 1']);
    expect(host.reads, hasLength(1));
  });

  test('reads the source beside a stream, which gives no frames', () async {
    final reader = backend.openFrames(_stream);
    (await reader.frameAt(Duration.zero))!.dispose();

    expect(host.calls, ['open fallback']);
  });

  test('a source found later is tried again', () async {
    final recorder = RecordingDiagnostics.install();
    final reader = backend.openFrames(const MediaKey.remote('late'));
    await expectLater(
      reader.frameAt(Duration.zero),
      throwsA(isA<VideoFrameFailed>()),
    );
    expect(
      recorder.events.single,
      isMpxEvent(
        op: PlayerOp.frameNotRead,
        level: MpxEventLevel.warning,
        fields: {'milliseconds': 0, 'exact': true},
      ),
    );

    sources[const MediaKey.remote('late')] = [_sourceOf('late')];
    final frame = await reader.frameAt(Duration.zero);
    expect(frame, isNotNull);
    frame!.dispose();
  });

  test('disposing the backend releases its readers', () async {
    host.hold = true;
    final waiting = backend.openFrames(_clip).frameAt(Duration.zero);
    await settle();
    await settle();

    backend.dispose();
    expect(await waiting, isNull);
    await settle();
    expect(host.calls, contains('close 1'));
    expect(await backend.openFrames(_clip).frameAt(Duration.zero), isNull);
  });
}
