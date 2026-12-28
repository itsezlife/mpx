import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/audio/native_sound_file.dart';
import 'package:mpx_core/src/audio/testing/native_sound_calls.dart';

/// What a [NativeSoundFilesContract] run needs besides the reader.
final class NativeSoundFilesHarness {
  /// Creates a harness around [files].
  const NativeSoundFilesHarness({
    required this.files,
    required this.sound,
    required this.broken,
    this.tolerance = 0,
  });

  /// The reader under test.
  final NativeSoundFiles files;

  /// A file it reads, of 9600 samples at least that are not all alike.
  final Uint8List sound;

  /// A file it cannot read.
  final Uint8List broken;

  /// How much of the energy of a block read after a seek may differ from the
  /// same block read in one go, for a codec whose decoder starts anew there.
  final double tolerance;
}

/// The contract every [NativeSoundFiles] meets, and with [runStreamed] every
/// [NativeSoundStreams]. It runs where there is native code.
abstract final class NativeSoundFilesContract {
  static const int _block = 960;

  static void _expectAlike(
    Float32List found,
    Float32List expected,
    double tolerance,
  ) {
    expect(found, hasLength(expected.length));
    var error = 0.0;
    var energy = 0.0;
    for (final (i, sample) in found.indexed) {
      final difference = sample - expected[i];
      error += difference * difference;
      energy += expected[i] * expected[i];
    }
    expect(error, lessThanOrEqualTo(energy * tolerance));
  }

  static CalledSoundFile _call(NativeSoundFile file) {
    final called = CalledSoundFile(file);
    addTearDown(called.close);
    return called;
  }

  /// Runs it as a test group. [create] builds a harness for each test.
  static void run(NativeSoundFilesHarness Function() create) {
    group('NativeSoundFiles contract', () {
      late NativeSoundFilesHarness harness;
      late NativeSoundFiles files;
      setUp(() {
        harness = create();
        files = harness.files;
      });

      test('is read from its start to its end, as long as it says', () {
        final file = _call(files.openNative(harness.sound));
        expect(file.file.length, greaterThanOrEqualTo(9600));
        final all = file.readAll();
        expect(all, hasLength(file.file.length * file.file.channels));
        expect(file.read(_block), isEmpty);
      });

      test('goes to any place, and on from there', () {
        final file = _call(files.openNative(harness.sound));
        final NativeSoundFile(:channels, :length) = file.file;
        final all = file.readAll();
        for (final at in [4321, 0, length - 10, 9000]) {
          expect(file.seek(at), 0);
          final end = at + _block < length ? at + _block : length;
          _expectAlike(
            file.read(_block)!,
            all.sublist(at * channels, end * channels),
            harness.tolerance,
          );
        }
        expect(file.seek(length), 0);
        expect(file.read(_block), isEmpty);
      });

      test('two of them do not disturb each other, nor does a change of the '
          'bytes', () {
        final bytes = Uint8List.fromList(harness.sound);
        final first = _call(files.openNative(bytes));
        final second = _call(files.openNative(bytes));
        bytes.fillRange(0, bytes.length, 0);
        final start = first.read(_block);
        final rest = first.readAll();
        expect(second.read(_block), start);
        expect(second.readAll(), rest);
      });

      test('fails for what it cannot read', () {
        expect(
          () => files.openNative(harness.broken),
          throwsA(isA<Exception>()),
        );
      });
    });
  }

  /// Runs [run] and what a [NativeSoundStreams] adds, as test groups.
  static void runStreamed(NativeSoundFilesHarness Function() create) {
    run(create);
    group('NativeSoundStreams contract', () {
      late NativeSoundFilesHarness harness;
      late NativeSoundStreams files;
      late Float32List whole;
      setUp(() {
        harness = create();
        files = harness.files as NativeSoundStreams;
        whole = _call(files.openNative(harness.sound)).readAll();
      });

      ArrivingSoundBytes arriving() {
        final bytes = ArrivingSoundBytes(harness.sound);
        addTearDown(bytes.dispose);
        return bytes;
      }

      void landMissed(ArrivingSoundBytes bytes) {
        final at = bytes.missed.last;
        bytes.land(at, at + 1024);
      }

      CalledSoundFile opened(ArrivingSoundBytes bytes) {
        while (true) {
          final file = files.openStreamed(bytes.bytes);
          if (file != null) return CalledSoundFile(file);
          landMissed(bytes);
        }
      }

      test('answers null until what its opening reads is there, and leaves '
          'the bytes to the caller', () {
        final bytes = arriving();
        expect(files.openStreamed(bytes.bytes), isNull);
        expect(bytes.missed, isNotEmpty);
        expect(bytes.isClosed, isFalse);
        final file = opened(bytes);
        expect(bytes.isClosed, isFalse);
        file.close();
        expect(bytes.isClosed, isTrue);
      });

      test('waits where bytes are missing, and loses no sample', () {
        final bytes = arriving();
        final file = opened(bytes);
        addTearDown(file.close);
        final heard = <double>[];
        while (true) {
          final next = file.read(_block);
          if (next == null) {
            landMissed(bytes);
          } else if (next.isEmpty) {
            break;
          } else {
            heard.addAll(next);
          }
        }
        expect(Float32List.fromList(heard), whole);
      });

      test('a seek that waits is made again and arrives', () {
        final bytes = arriving();
        final file = opened(bytes);
        addTearDown(file.close);
        final channels = file.file.channels;
        const at = 7000;
        while (file.seek(at) == NativeSoundBytes.waits) {
          landMissed(bytes);
        }
        final heard = <double>[];
        while (heard.length < _block * channels) {
          final next = file.read(_block - heard.length ~/ channels);
          next == null ? landMissed(bytes) : heard.addAll(next);
        }
        _expectAlike(
          Float32List.fromList(heard),
          whole.sublist(at * channels, (at + _block) * channels),
          harness.tolerance,
        );
      });

      test('bytes that cannot be read fail the opening, and stay the '
          "caller's", () {
        final bytes = arriving()..answer = -1;
        expect(
          () => files.openStreamed(bytes.bytes),
          throwsA(isA<Exception>()),
        );
        expect(bytes.isClosed, isFalse);
      });
    });
  }
}
