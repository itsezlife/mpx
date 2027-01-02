@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:test/test.dart';

// The platform may clear a cache folder at any time, also under a running
// app, and may leave some of its files: here the index stays and payloads go.
void main() {
  group('A payload file removed behind the store', () {
    late Directory folder;
    late IRangedBytesStore store;

    const whole = BytesCacheKey('whole');
    const kept = BytesCacheKey('kept');
    const alias = BytesCacheKey('alias');

    Future<IRangedBytesStore> open() async =>
        await BytesCache.open(
              directory: folder.path,
              diagnostics: const BytesDiagnostics.silent(),
              throwOnOpenFailure: true,
            )
            as IRangedBytesStore;

    void lose(BytesCacheKey key) =>
        File('${folder.path}/${key.value}').deleteSync();

    setUp(() async {
      folder = Directory.systemTemp.createTempSync('lost_payload');
      addTearDown(() => folder.deleteSync(recursive: true));
      store = await open();
      addTearDown(() => store.close());
      await store.write(whole, Uint8List.fromList([1, 2, 3]));
      await store.write(kept, Uint8List.fromList([4, 5]));
    });

    test('is not leased, and its key holds nothing from then on', () async {
      lose(whole);

      expect(await store.leaseFile(whole), isNull);
      expect(store.contains(whole), isFalse);
      expect(await store.leaseFile(kept), isNotNull);
    });

    test('leaves no key that reads it', () async {
      await store.alias(whole, alias);
      lose(whole);

      expect(await store.leaseFile(alias), isNull);
      expect(store.contains(alias), isFalse);
      expect(store.contains(whole), isFalse);
    });

    test('opens as an empty ranged resource, to be fetched again', () async {
      lose(whole);

      final lease = await store.openRanged(whole);
      addTearDown(lease.release);

      expect(store.rangesOf(whole)!.ranges.isEmpty, isTrue);
      expect(File(lease.path).existsSync(), isTrue);
    });

    test('opens an alias of it as an empty ranged resource', () async {
      await store.alias(whole, alias);
      lose(whole);

      final lease = await store.openRanged(alias);
      addTearDown(lease.release);

      expect(store.rangesOf(alias)!.ranges.isEmpty, isTrue);
      expect(File(lease.path).existsSync(), isTrue);
    });

    test('takes a new write, which is then leased', () async {
      lose(whole);
      await store.leaseFile(whole);
      await store.write(whole, Uint8List.fromList([9]));

      final lease = (await store.leaseFile(whole))!;
      expect(File(lease.path).readAsBytesSync(), [9]);
    });

    test('is not held by the store opened next', () async {
      await store.close();
      lose(whole);
      store = await open();

      expect(store.contains(whole), isFalse);
      expect(store.contains(kept), isTrue);
    });
  });
}
