import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/models/speech_model_file.dart';
import 'package:mpx_speech/src/models/speech_model_storage.dart';

/// The contract every [SpeechModelStorage] meets; see its documentation.
abstract final class SpeechModelStorageContract {
  /// Runs it as a test group. [create] makes an empty place for each test and
  /// gives what opens a storage there, as often as it is called; [unpacks]
  /// says whether the storage unpacks.
  static void run(
    FutureOr<SpeechModelStorage Function()> Function() create, {
    bool unpacks = true,
  }) {
    group('SpeechModelStorage contract', () {
      late SpeechModelStorage Function() at;
      late SpeechModelStorage storage;

      setUp(() async {
        at = await create();
        storage = at();
        await storage.open();
      });

      SpeechModelFile fileOf(List<int> bytes, {String? hash}) =>
          SpeechModelFile.checked(
            id: const SpeechModelId('one'),
            kind: SpeechModelKind.recogniser,
            languages: const [SpokenLanguage('en')],
            version: 1,
            size: bytes.length,
            sha256: hash ?? sha256.convert(bytes).toString(),
          );

      Future<void> add(SpeechFileHash sha256, List<int> bytes) async {
        final part = await storage.part(sha256);
        await part.add(bytes);
        await part.close();
      }

      test('a part outlives a restart and goes on at its end', () async {
        final bytes = Uint8List.fromList(utf8.encode('the whole model'));
        final file = fileOf(bytes);
        await add(file.sha256, bytes.sublist(0, 4));
        await add(file.sha256, bytes.sublist(4, 9));
        storage = at();
        expect((await storage.open()).parts, {file.sha256: 9});
        final part = await storage.part(file.sha256);
        expect(part.length, 9);
        await part.add(bytes.sublist(9));
        expect(part.length, bytes.length);
        await part.close();
        await storage.land(file, record: 'about it');
        expect(await storage.dataOf(file.sha256).read(), bytes);
      });

      test('a file that landed is there after a restart', () async {
        final file = fileOf(utf8.encode('model'));
        expect(await storage.holds(file.sha256), isFalse);
        await add(file.sha256, utf8.encode('model'));
        await storage.land(file, record: 'about it');
        storage = at();
        final contents = await storage.open();
        expect(contents.records, {file.sha256: 'about it'});
        expect(contents.parts, isEmpty);
        expect(await storage.holds(file.sha256), isTrue);
      });

      test('a wrong hash lands nothing', () async {
        final file = fileOf(const [1, 2, 3], hash: '0' * 64);
        await add(file.sha256, const [1, 2, 3]);
        await expectLater(
          storage.land(file, record: ''),
          throwsA(isA<SpeechModelBroken>()),
        );
        expect(await storage.holds(file.sha256), isFalse);
        final contents = await storage.open();
        expect(contents.records, isEmpty);
        expect(contents.parts, {file.sha256: 3});
      });

      if (unpacks) {
        // "speech, packed" by gzip.
        final packed = base64Decode(
          'H4sIAAAAAAAC/ysuSE1NztBRKEhMzk5NAQBGdQhADgAAAA==',
        );

        test('a gzipped file is unpacked', () async {
          final file = fileOf(packed);
          await add(file.sha256, packed);
          await storage.land(file, record: '');
          expect(
            utf8.decode(await storage.dataOf(file.sha256).read()),
            'speech, packed',
          );
        });

        test('one that cannot be unpacked is broken', () async {
          final spoiled = Uint8List.fromList(packed)..fillRange(10, 20, 0xff);
          final file = fileOf(spoiled);
          await add(file.sha256, spoiled);
          await expectLater(
            storage.land(file, record: ''),
            throwsA(isA<SpeechModelBroken>()),
          );
          expect(await storage.holds(file.sha256), isFalse);
        });
      }

      test('removed, a file and its part are gone', () async {
        final whole = fileOf(const [1, 2]);
        final half = fileOf(const [3, 4]);
        await add(whole.sha256, const [1, 2]);
        await storage.land(whole, record: '');
        await add(half.sha256, const [3]);
        await storage.remove(whole.sha256);
        await storage.remove(half.sha256);
        await storage.remove(half.sha256);
        final contents = await storage.open();
        expect(contents.records, isEmpty);
        expect(contents.parts, isEmpty);
        await expectLater(
          storage.dataOf(whole.sha256).read(),
          throwsA(anything),
        );
      });

      test('choices are kept, the last ones', () async {
        expect((await storage.open()).choices, isNull);
        await storage.keepChoices('one');
        await storage.keepChoices('två');
        expect((await at().open()).choices, 'två');
      });

      test('work on one file is done one after the other', () async {
        final order = <int>[];
        final file = fileOf(const [1]);
        expect(
          await storage.alone(file.sha256, () async {
            order.add(1);
            return 7;
          }),
          7,
        );
        await storage.alone(file.sha256, () async => order.add(2));
        expect(order, [1, 2]);
      });
    });
  }
}
