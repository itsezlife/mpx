import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

// The hook is not part of lib/: it is reached by path.
import '../../hook/src/artifact_check.dart';
import '../../hook/src/prebuilt_download.dart';
import '../../hook/src/prebuilt_manifest.dart';
import '../../hook/src/targets.dart';
import 'support/library_headers.dart';

const _target = TinyasrTarget(OS.macOS, Architecture.arm64);

/// A thin arm64 Mach-O header followed by filler: sound for [_target].
final _payload = [...machoLibrary(machoArmCpu), ...utf8.encode('dylib ' * 50)];
final _digest = sha256.convert(_payload).toString();

PrebuiltArtifact _artifact({
  String? sha256,
  int? size,
  String file = 'libtinyasr_ffi.dylib',
}) => PrebuiltArtifact(
  file: file,
  sha256: sha256 ?? _digest,
  size: size ?? _payload.length,
);

void main() {
  late Directory cache;
  late HttpServer server;
  late Uri url;
  var requests = 0;
  late Future<void> Function(HttpRequest request) handler;
  HttpOverrides? overrides;

  setUp(() async {
    // The hook runs at build time, with the real HTTP client; a test binding
    // set up by another suite in this process answers every request 400.
    overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    cache = Directory.systemTemp.createTempSync('prebuilt_download_test');
    requests = 0;
    handler = (request) async {
      request.response.add(_payload);
      await request.response.close();
    };
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    url = Uri.parse('http://127.0.0.1:${server.port}/libtinyasr_ffi.dylib');
    server.listen((request) {
      requests++;
      unawaited(handler(request));
    });
  });

  tearDown(() async {
    await server.close(force: true);
    cache.deleteSync(recursive: true);
    HttpOverrides.global = overrides;
  });

  Future<PrebuiltFetch> fetch({
    PrebuiltArtifact? artifact,
    TinyasrTarget target = _target,
    Duration timeout = const Duration(seconds: 5),
    Duration maxDuration = const Duration(seconds: 30),
  }) => fetchPrebuilt(
    artifact: artifact ?? _artifact(),
    url: url,
    cacheDir: cache,
    problemOf: (library) => artifactProblem(library, target),
    timeout: timeout,
    maxDuration: maxDuration,
  );

  /// Serves [bytes] and returns the artifact that pins them.
  PrebuiltArtifact serve(List<int> bytes, {String file = 'libtinyasr_ffi.so'}) {
    handler = (request) async {
      request.response.add(bytes);
      await request.response.close();
    };
    return PrebuiltArtifact(
      file: file,
      sha256: sha256.convert(bytes).toString(),
      size: bytes.length,
    );
  }

  /// Every file left anywhere under the cache.
  List<String> leftovers() => [
    for (final e in cache.listSync(recursive: true))
      if (e is File) e.path,
  ];

  group('fetchPrebuilt', () {
    test('downloads, verifies and stores under the sha256', () async {
      final result = await fetch();

      final ready = result as PrebuiltReady;
      expect(ready.file.readAsBytesSync(), _payload);
      expect(ready.file.path, contains(_digest));
      expect(ready.file.path, endsWith('libtinyasr_ffi.dylib'));
      expect(leftovers(), [ready.file.path], reason: 'no temp file remains');
    });

    test('is made again when it gave nothing', () async {
      handler = (request) async {
        if (requests == 1) {
          request.response.statusCode = HttpStatus.serviceUnavailable;
        } else {
          request.response.add(_payload);
        }
        await request.response.close();
      };

      final result = await fetchPrebuilt(
        artifact: _artifact(),
        url: url,
        cacheDir: cache,
        problemOf: (library) => artifactProblem(library, _target),
        attempts: 2,
        retryDelay: Duration.zero,
      );

      expect(result, isA<PrebuiltReady>());
      expect(requests, 2);
    });

    test('a 404 is unavailable and leaves nothing', () async {
      handler = (request) async {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      };

      final result = await fetch();

      expect(
        (result as PrebuiltUnavailable).reason,
        allOf(contains('404'), contains(url.toString())),
      );
      expect(leftovers(), isEmpty);
    });

    test('a truncated body is unavailable and leaves nothing', () async {
      handler = (request) async {
        request.response.contentLength = _payload.length;
        final socket = await request.response.detachSocket();
        socket.add(_payload.sublist(0, 10));
        await socket.flush();
        socket.destroy();
      };

      final result = await fetch();

      expect(result, isA<PrebuiltUnavailable>());
      expect(leftovers(), isEmpty);
    });

    test('a wrong sha256 is refused and the file deleted', () async {
      final result = await fetch(artifact: _artifact(sha256: 'ab' * 32));

      expect(
        (result as PrebuiltUnavailable).reason,
        allOf(contains('sha256'), contains('ab' * 32)),
      );
      expect(leftovers(), isEmpty);
    });

    test('a wrong size is refused and the file deleted', () async {
      final result = await fetch(
        artifact: _artifact(size: _payload.length + 5),
      );

      expect(
        (result as PrebuiltUnavailable).reason,
        contains('${_payload.length + 5}'),
      );
      expect(leftovers(), isEmpty);
    });

    test(
      'a body longer than the declared size is not buffered whole',
      () async {
        final result = await fetch(artifact: _artifact(size: 10));

        expect(result, isA<PrebuiltUnavailable>());
        expect(leftovers(), isEmpty);
      },
    );

    test('a slow server hits the timeout', () async {
      final never = Completer<void>();
      handler = (request) => never.future;

      final watch = Stopwatch()..start();
      final result = await fetch(timeout: const Duration(milliseconds: 300));

      expect((result as PrebuiltUnavailable).reason, contains('timed out'));
      expect(watch.elapsed, lessThan(const Duration(seconds: 4)));
      expect(leftovers(), isEmpty);
    });

    test('a slow but steady download is not cut off: the timeout is for a '
        'stall, not the whole transfer', () async {
      handler = (request) async {
        request.response
          ..bufferOutput = false
          ..contentLength = _payload.length;
        // Four slices, each well inside the timeout, together past it.
        final slice = (_payload.length / 4).ceil();
        for (var at = 0; at < _payload.length; at += slice) {
          final end = at + slice < _payload.length
              ? at + slice
              : _payload.length;
          request.response.add(_payload.sublist(at, end));
          await request.response.flush();
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
        await request.response.close();
      };

      final result = await fetch(timeout: const Duration(milliseconds: 300));

      expect(
        result,
        isA<PrebuiltReady>(),
        reason: '$result ${result is PrebuiltUnavailable ? result.reason : ''}',
      );
    });

    test('an unreachable server is unavailable, not an exception', () async {
      await server.close(force: true);

      final result = await fetch();

      expect(result, isA<PrebuiltUnavailable>());
    });

    test('a verified cached file is reused with no network at all', () async {
      final first = await fetch() as PrebuiltReady;
      await server.close(force: true);
      final before = requests;

      final second = await fetch();

      expect((second as PrebuiltReady).file.path, first.file.path);
      expect(requests, before);
    });

    test('a cached file that no longer verifies is replaced', () async {
      final first = await fetch() as PrebuiltReady;
      first.file.writeAsBytesSync(List.filled(_payload.length, 0));
      final before = requests;

      final second = await fetch() as PrebuiltReady;

      expect(second.file.readAsBytesSync(), _payload);
      expect(requests, before + 1);
    });

    test(
      'a corrupt cached file is deleted when it cannot be replaced',
      () async {
        final first = await fetch() as PrebuiltReady;
        first.file.writeAsBytesSync(List.filled(_payload.length, 0));
        await server.close(force: true);

        final result = await fetch();

        expect(result, isA<PrebuiltUnavailable>());
        expect(first.file.existsSync(), isFalse);
      },
    );

    test('a partial temp file is never taken for the artifact', () async {
      await server.close(force: true);
      final dir = Directory('${cache.path}/$_digest')..createSync();
      File('${dir.path}/libtinyasr_ffi.dylib.part').writeAsBytesSync(_payload);

      final result = await fetch();

      expect(result, isA<PrebuiltUnavailable>());
      expect(File('${dir.path}/libtinyasr_ffi.dylib').existsSync(), isFalse);
    });
  });

  group('fetchPrebuilt checks the library against its target', () {
    const androidArm64 = TinyasrTarget(OS.android, Architecture.arm64);

    test('a library of another architecture is refused though its hash is '
        'right, and nothing is left to register', () async {
      final wrong = serve(soundElf(machine: elfX8664));

      final result = await fetch(artifact: wrong, target: androidArm64);

      expect(
        (result as PrebuiltUnavailable).reason,
        allOf(contains('0x3e'), contains('0xb7')),
      );
      expect(leftovers(), isEmpty);
    });

    test('a 4 KB aligned Android library is refused', () async {
      final unaligned = serve(
        elfLibrary(machine: elfAarch64, segments: [(ptLoad, 0x1000)]),
      );

      final result = await fetch(artifact: unaligned, target: androidArm64);

      expect((result as PrebuiltUnavailable).reason, contains('16 KB'));
      expect(leftovers(), isEmpty);
    });

    test('a library that fits its target is ready', () async {
      final sound = serve(soundElf(machine: elfAarch64));

      final result = await fetch(artifact: sound, target: androidArm64);

      expect(result, isA<PrebuiltReady>());
    });

    test(
      'a cached file that fails the check is deleted, not trusted',
      () async {
        final wrong = serve(soundElf(machine: elfX8664));
        // A first fetch for a target it fits puts it in the cache.
        const linuxX64 = TinyasrTarget(OS.linux, Architecture.x64);
        final first = await fetch(artifact: wrong, target: linuxX64);
        expect(first, isA<PrebuiltReady>());
        final before = requests;

        final second = await fetch(artifact: wrong, target: androidArm64);

        expect(second, isA<PrebuiltUnavailable>());
        expect(leftovers(), isEmpty);
        expect(requests, before, reason: 'the same bytes would fail again');
      },
    );
  });

  group('fetchPrebuilt under hostile conditions', () {
    // File permissions and symbolic links behave differently on Windows.
    final posixOnly = Platform.isWindows ? 'POSIX file system only' : null;

    test('a cleanup that fails never replaces the verdict or throws', () async {
      // The server sends the body, then (once the .part file exists) takes
      // away the right to delete in its directory before it ends the
      // response. The file fails its hash, and removing it then fails too.
      final dir = Directory('${cache.path}/${'ab' * 32}');
      handler = (request) async {
        request.response.add(_payload);
        await request.response.flush();
        while (!(dir.existsSync() &&
            dir.listSync().any((e) => e.path.endsWith('.part')))) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        await Process.run('chmod', ['555', dir.path]);
        await request.response.close();
      };
      addTearDown(() => Process.runSync('chmod', ['755', dir.path]));

      final result = await fetch(artifact: _artifact(sha256: 'ab' * 32));

      final reason = (result as PrebuiltUnavailable).reason;
      expect(reason, contains('sha256'), reason: 'the verdict is kept');
      expect(reason, contains('could not delete'));
    }, skip: posixOnly);

    test('a timeout ends the transfer and no write follows it', () async {
      // A raw socket, because an HttpServer cannot tell that its client has
      // gone: this one sees the end of the connection as the end of its read
      // side. It answers 200 and then trickles the body for ever.
      final raw = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(raw.close);
      final clientGone = Completer<void>();
      raw.listen((socket) {
        // The reset also fails the write side; it is the expected end.
        unawaited(socket.done.then<void>((_) {}, onError: (Object _) {}));
        socket.listen(
          (_) {},
          onDone: () {
            if (!clientGone.isCompleted) clientGone.complete();
          },
          onError: (Object _) {
            if (!clientGone.isCompleted) clientGone.complete();
          },
        );
        socket.write(
          'HTTP/1.1 200 OK\r\ncontent-length: ${_payload.length}\r\n\r\n',
        );
        Timer.periodic(const Duration(milliseconds: 20), (timer) {
          if (clientGone.isCompleted) return timer.cancel();
          try {
            socket.add([1]);
          } on Object {
            timer.cancel();
          }
        });
      });
      url = Uri.parse('http://127.0.0.1:${raw.port}/libtinyasr_ffi.dylib');

      // The trickle never stalls, so the ceiling on the whole fetch ends it.
      final result = await fetch(
        timeout: const Duration(milliseconds: 300),
        maxDuration: const Duration(milliseconds: 600),
      );

      expect((result as PrebuiltUnavailable).reason, contains('timed out'));
      expect(leftovers(), isEmpty);
      await clientGone.future.timeout(
        const Duration(seconds: 3),
        onTimeout: () => fail('the connection was left open after the timeout'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(leftovers(), isEmpty, reason: 'nothing is written afterwards');
    });

    test('a redirect to a URL that is not HTTPS is not followed', () async {
      var followed = 0;
      handler = (request) async {
        if (request.uri.path == '/elsewhere') {
          followed++;
          request.response.add(_payload);
        } else {
          request.response.statusCode = HttpStatus.found;
          request.response.headers.set(
            HttpHeaders.locationHeader,
            'http://127.0.0.1:${server.port}/elsewhere',
          );
        }
        await request.response.close();
      };

      final result = await fetch();

      expect(
        (result as PrebuiltUnavailable).reason,
        allOf(contains('redirect'), contains('HTTPS')),
      );
      expect(followed, 0);
      expect(leftovers(), isEmpty);
    });

    test('a relative redirect is resolved, and refused all the same', () async {
      handler = (request) async {
        request.response.statusCode = HttpStatus.movedPermanently;
        request.response.headers.set(HttpHeaders.locationHeader, '/elsewhere');
        await request.response.close();
      };

      final result = await fetch();

      expect((result as PrebuiltUnavailable).reason, contains('HTTPS'));
      expect(requests, 1);
    });

    test('a symlinked cache file is not trusted, and its target is left '
        'alone', () async {
      final outside = File('${cache.parent.path}/outside_${pid}_lib')
        ..writeAsBytesSync(_payload);
      addTearDown(() {
        if (outside.existsSync()) outside.deleteSync();
      });
      final dir = Directory('${cache.path}/$_digest')..createSync();
      Link('${dir.path}/libtinyasr_ffi.dylib').createSync(outside.path);
      final before = requests;

      final result = await fetch();

      final file = (result as PrebuiltReady).file;
      expect(
        FileSystemEntity.typeSync(file.path, followLinks: false),
        FileSystemEntityType.file,
        reason: 'a regular file replaced the link',
      );
      expect(requests, before + 1, reason: 'it was fetched, not trusted');
      expect(outside.readAsBytesSync(), _payload);
    }, skip: posixOnly);

    test('a cache directory that is a link out is replaced, not written '
        'through', () async {
      final outside = Directory.systemTemp.createTempSync('prebuilt_outside');
      addTearDown(() => outside.deleteSync(recursive: true));
      File('${outside.path}/libtinyasr_ffi.dylib').writeAsBytesSync(_payload);
      Link('${cache.path}/$_digest').createSync(outside.path);
      final before = requests;

      final result = await fetch();

      final file = (result as PrebuiltReady).file;
      expect(
        file.resolveSymbolicLinksSync(),
        startsWith(cache.resolveSymbolicLinksSync()),
      );
      expect(requests, before + 1);
      expect(
        outside.listSync().map((e) => e.uri.pathSegments.last),
        ['libtinyasr_ffi.dylib'],
        reason: 'nothing was written into the link target',
      );
    }, skip: posixOnly);
  });
}
