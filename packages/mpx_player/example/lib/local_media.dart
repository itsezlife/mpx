import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:http_bytes_cache/native_reader.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/native.dart';

/// The example's media on a loopback origin that answers range requests,
/// fetched into a bytes cache and played by the platform backend through
/// the cache's native reader: the same path a real host's CDN bytes take.
final class LocalMedia {
  LocalMedia._(
    this._server,
    this._directory,
    this._loose,
    this._store,
    this._client,
    this._ranged,
    this._readers,
    this._origin,
    this._sourcesOf,
    this.backend,
  );

  /// A 12 s clip with sound.
  static const MediaKey clip = MediaKey.remote('clip');

  /// The same clip as an HLS stream (three 4 s segments), with the MP4 as
  /// the fallback for players that open progressive files only (Apple).
  static const MediaKey stream = MediaKey.remote('stream');

  /// A 6 s clip turned by its track, each frame of its own grey.
  static const MediaKey turned = MediaKey.remote('turned');

  /// 3 s of smooth colours, 320 x 180, in BT.709: what an effect chain is
  /// compared on.
  static const MediaKey tones = MediaKey.remote('tones');

  /// [tones] turned by its track, shown as 180 x 320.
  static const MediaKey tonesTurned = MediaKey.remote('tones_turned');

  /// 2 s of smooth colours in HLG, 320 x 180.
  static const MediaKey tonesHdr = MediaKey.remote('tones_hlg');

  /// 3 s at 30 frames a second, 320 x 180, each frame with its number in it.
  static const MediaKey named = MediaKey.remote('named');

  /// [named] turned by its track; upright it is 320 x 180 too.
  static const MediaKey namedTurned = MediaKey.remote('named_turned');

  /// [named] in HLG.
  static const MediaKey namedHdr = MediaKey.remote('named_hlg');

  /// Grey, 320 x 180, with a white flash; its picture begins at 500 ms, its
  /// sound at 0.
  static const MediaKey late = MediaKey.remote('late_empty_edit');

  /// The like without an edit list: its first frame is at 67 ms.
  static const MediaKey lateUnlisted = MediaKey.remote('late_no_edit_list');

  /// 12 s of two quiet tones as an Ogg/Opus file, which `PcmPlayerBackend`
  /// plays; [openPcm].
  static const MediaKey$Remote ogg = MediaKey$Remote('song.ogg');

  /// The like as an MP3.
  static const MediaKey$Remote mp3 = MediaKey$Remote('song.mp3');

  /// The like as AAC in an MP4.
  static const MediaKey$Remote m4a = MediaKey$Remote('song.m4a');

  /// The like as FLAC.
  static const MediaKey$Remote flac = MediaKey$Remote('song.flac');

  /// [song] with another of its MIME types, [mimeType].
  static MediaKey$Remote typed(MediaKey$Remote song, String mimeType) =>
      MediaKey$Remote('${song.id}?$mimeType');

  /// The song in the file at [path] of this device.
  static MediaKey$Remote songAt(String path) =>
      MediaKey$Remote(Uri.file(path).toString());

  /// The MIME type [key] is served and played as.
  static String mimeTypeOf(MediaKey key) =>
      _mimeTypeOf((key as MediaKey$Remote).id);

  static String _mimeTypeOf(String path) => switch (path.split('.').last) {
    final name when name.contains('?') => name.split('?').last,
    'm3u8' => 'application/vnd.apple.mpegurl',
    'ts' => 'video/mp2t',
    'ogg' => 'audio/ogg',
    'mp3' => 'audio/mpeg',
    'm4a' => 'audio/mp4',
    'flac' => 'audio/flac',
    _ => 'video/mp4',
  };

  /// The turned clip as a file on the device, past the bytes cache.
  static const MediaKey file = MediaKey.remote('file');

  /// 12 s of a drawn voice, an Ogg/Opus file; loud, as the two chords are.
  static const MediaKey$Remote voice = MediaKey$Remote('voice.ogg');

  /// 12 s of a chord, an MP3 file.
  static const MediaKey$Remote chord = MediaKey$Remote('chord.mp3');

  /// The same chord as an M4A file.
  static const MediaKey$Remote chordM4a = MediaKey$Remote('chord.m4a');

  /// Bytes that are no video.
  static const MediaKey garbage = MediaKey.remote('garbage');

  final HttpServer _server;
  final Directory _directory;
  final Directory _loose;
  final IBytesStore _store;
  final HttpBytesClient _client;
  final RangedBytes _ranged;
  final NativeRangedReaders _readers;
  final Uri _origin;
  final PlayerSourcesOf _sourcesOf;

  /// The platform backend over the cache.
  final NativePlayerBackend backend;

  /// Serves the bundled clip and opens a fresh cache.
  static Future<LocalMedia> start() async {
    Future<Uint8List> asset(String name) async {
      final data = await rootBundle.load('assets/$name');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    }

    final noise = Random(7);
    final files = <String, Uint8List>{
      'clip': await asset('clip.mp4'),
      for (final name in const [
        'turned',
        'tones',
        'tones_turned',
        'tones_hlg',
        'named',
        'named_turned',
        'named_hlg',
        'late_empty_edit',
        'late_no_edit_list',
      ])
        name: await asset('$name.mp4'),
      for (final song in const [ogg, mp3, m4a, flac, voice, chord, chordM4a])
        song.id: await asset(song.id),
      'garbage': Uint8List.fromList(
        List.generate(64 * 1024, (_) => noise.nextInt(256)),
      ),
      for (final part in _streamParts)
        'stream/$part': await asset('stream/$part'),
    };
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    late final LocalMedia media;
    server.listen((request) {
      if (!media.originOnline) {
        request.response.statusCode = HttpStatus.serviceUnavailable;
        unawaited(request.response.close());
        return;
      }
      media._requests.add(request.uri.path);
      unawaited(_serve(request, files));
    });
    final directory = await Directory.systemTemp.createTemp('mpx_player_');
    // Not in the cache's folder, which the cache keeps to its own files.
    final loose = await Directory.systemTemp.createTemp('mpx_player_file_');
    final turnedFile = File('${loose.path}/turned.mp4');
    await turnedFile.writeAsBytes(files['turned']!);
    final store = await BytesCache.open(
      directory: directory.path,
      throwOnOpenFailure: true,
    );
    final client = HttpBytesClient();
    final ranged = RangedBytes(store: store, client: client);
    final readers = NativeRangedReaders(ranged);
    final origin = Uri.parse('http://127.0.0.1:${server.port}');
    List<PlayerSource> sourcesOf(MediaKey key) => switch (key) {
      MediaKey$Remote(id: 'stream') => [
        PlayerSource.hls(
          RangedRequest(
            url: origin.resolve('/stream/index.m3u8'),
            cacheKey: const BytesCacheKey('player-stream'),
          ),
        ),
        PlayerSource(
          RangedRequest(
            url: origin.resolve('/clip'),
            cacheKey: const BytesCacheKey('player-clip'),
          ),
        ),
      ],
      MediaKey$Remote(id: 'file') => [PlayerSource.local(turnedFile.uri)],
      MediaKey$Remote(:final id) when id.startsWith('file:') => [
        PlayerSource.local(Uri.parse(id), mimeType: _mimeTypeOf(id)),
      ],
      MediaKey$Remote(:final id) when files.containsKey(id.split('?').first) =>
        [
          PlayerSource(
            RangedRequest(
              url: origin.resolve('/$id'),
              cacheKey: BytesCacheKey('player-$id'),
            ),
            mimeType: _mimeTypeOf(id),
          ),
        ],
      _ => const [],
    };
    final backend = NativePlayerBackend(
      readers: readers,
      backgroundAudio: true,
      playlists: BytesResolver(cache: store, client: client),
      sourcesOf: sourcesOf,
    );
    return media = LocalMedia._(
      server,
      directory,
      loose,
      store,
      client,
      ranged,
      readers,
      origin,
      sourcesOf,
      backend,
    );
  }

  /// The players of the Ogg/Opus files over the same cache, with the host's
  /// codec and arbiter; the caller's to dispose.
  PcmPlayerBackend openPcm({
    required NativeSoundFiles files,
    required SoundArbiter arbiter,
  }) => PcmPlayerBackend(
    files: files,
    ranged: _ranged,
    readers: _readers,
    sourcesOf: _sourcesOf,
    arbiter: arbiter,
  );

  /// Publishes [key]'s bytes to the native reader as content a decoder
  /// reads in place (a still extractor); releasing it withdraws them.
  Future<FetchedContent> publish(MediaKey key) async {
    final id = (key as MediaKey$Remote).id;
    final cacheKey = BytesCacheKey('content-$id');
    final publication = await _readers.publish(
      RangedRequest(url: _origin.resolve('/$id'), cacheKey: cacheKey),
    );
    return FetchedContent.ranged(
      readerApi: NativeRangedReaders.apiAddress,
      key: cacheKey.value,
      onRelease: () => unawaited(publication.close()),
    );
  }

  final List<String> _requests = [];

  /// The paths the origin was asked for, in order.
  List<String> get originRequests => List.unmodifiable(_requests);

  /// Whether the origin answers; offline, as in airplane mode, it fails
  /// every request and what plays comes from the cache.
  bool originOnline = true;

  /// Stops everything and deletes the cache.
  Future<void> close() async {
    backend.dispose();
    await _readers.close();
    await _ranged.close();
    await _client.close();
    await _store.close();
    await _server.close(force: true);
    await _directory.delete(recursive: true);
    await _loose.delete(recursive: true);
  }

  static Future<void> _serve(
    HttpRequest request,
    Map<String, Uint8List> files,
  ) async {
    final response = request.response;
    final path = request.uri.path.substring(1);
    final body = files[path];
    if (body == null) {
      response.statusCode = HttpStatus.notFound;
      return response.close();
    }
    response.headers
      ..set(HttpHeaders.acceptRangesHeader, 'bytes')
      ..contentType = ContentType.parse(_mimeTypeOf(path));
    final range = RegExp(
      r'bytes=(\d+)-(\d*)',
    ).firstMatch(request.headers.value(HttpHeaders.rangeHeader) ?? '');
    if (range == null) {
      response.contentLength = body.length;
      response.add(body);
      return response.close();
    }
    final start = int.parse(range.group(1)!);
    final last = range.group(2)!.isEmpty
        ? body.length - 1
        : min(int.parse(range.group(2)!), body.length - 1);
    response
      ..statusCode = HttpStatus.partialContent
      ..headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$last/${body.length}',
      )
      ..contentLength = last - start + 1
      ..add(body.sublist(start, last + 1));
    return response.close();
  }

  static const List<String> _streamParts = [
    'index.m3u8',
    'seg-0.ts',
    'seg-1.ts',
    'seg-2.ts',
  ];
}
