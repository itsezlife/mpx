// By hand only: fetches the three small files from the public repository,
// going away in the middle of one.
//
//   flutter test tool/real_download_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/mpx_speech.dart';

void main() {
  test('the real repository', () async {
    final directory = Directory.systemTemp.createTempSync('mpx_speech_real');
    addTearDown(() => directory.deleteSync(recursive: true));
    SpeechModelStore open() => SpeechModelStore(
      storage: SpeechModelStorage(directory.path),
      policy: const SpeechFetchPolicy(
        goesOnAfter: [],
        tellsEvery: Duration.zero,
      ),
      onError: (error, _) => stdout.writeln('error: $error'),
    );

    final first = open();
    final arrived = await first
        .deliver(isAsked: true)
        .whereType<SpeechModelDelivery$Arriving>()
        .firstWhere((delivery) => delivery.download.received > 2500000);
    first.dispose();
    stdout.writeln('went away at ${arrived.download}');
    await Future<void>.delayed(const Duration(seconds: 1));
    for (final file in directory.listSync().whereType<File>()) {
      stdout.writeln('  ${file.uri.pathSegments.last} ${file.lengthSync()}');
    }

    final watch = Stopwatch()..start();
    final second = open();
    addTearDown(second.dispose);
    SpeechDownload? begun;
    SpeechModelSet? files;
    await for (final delivery in second.deliver(isAsked: true)) {
      switch (delivery) {
        case SpeechModelDelivery$Arriving(:final download):
          begun ??= download;
        case SpeechModelDelivery$Ready(files: final ready):
          files = ready;
        case SpeechModelDelivery$Failed(:final reason):
          fail(reason.name);
      }
    }
    stdout.writeln('went on at $begun, ready after ${watch.elapsed}');
    expect(File(files!.detector.path!).lengthSync(), 2204103);
    expect(File(files.identifier!.path!).lengthSync(), 4443098);
    while ((await second.deliver().last as SpeechModelDelivery$Ready)
            .files
            .paragraphs ==
        null) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    for (final file in directory.listSync().whereType<File>()) {
      stdout.writeln('  ${file.uri.pathSegments.last} ${file.lengthSync()}');
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}

extension on Stream<Object?> {
  Stream<T> whereType<T>() => where((event) => event is T).cast<T>();
}
