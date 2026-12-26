import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/src/library/playback_library_source.dart';

/// What [PlaybackLibrarySourceContract] tests: a source and what moves it.
final class PlaybackLibrarySourceSubject {
  /// Creates a subject.
  const PlaybackLibrarySourceSubject({
    required this.source,
    required this.change,
  });

  /// The source: at its top a folder of items at least.
  final PlaybackLibrarySource source;

  /// Changes its folders, as the host's data does.
  final FutureOr<void> Function() change;
}

/// What every [PlaybackLibrarySource] does.
abstract final class PlaybackLibrarySourceContract {
  /// Declares the tests over the sources [create] makes.
  static void run(FutureOr<PlaybackLibrarySourceSubject> Function() create) {
    late PlaybackLibrarySourceSubject subject;
    late PlaybackLibrarySource source;

    setUp(() async {
      subject = await create();
      source = subject.source;
    });

    /// Every folder with its path, from the top down.
    Future<Map<String, PlaybackFolder>> walk([
      List<String> path = const [],
    ]) async => {
      for (final folder in await source.folders(path)) ...{
        [...path, folder.id].join('/'): folder,
        if (folder.source == null) ...await walk([...path, folder.id]),
      },
    };

    test('has folders of items, each under a name of its own', () async {
      final top = await source.folders(const []);
      expect(top, isNotEmpty);
      expect({for (final folder in top) folder.id}, hasLength(top.length));
      final all = await walk();
      expect(all.values.any((folder) => folder.source != null), isTrue);
      expect(
        all.values.map((folder) => folder.title),
        everyElement(isNotEmpty),
      );
    });

    test('has nothing in a folder of items and in one not there', () async {
      final MapEntry(key: path) = (await walk()).entries.firstWhere(
        (entry) => entry.value.source != null,
      );
      expect(await source.folders(path.split('/')), isEmpty);
      expect(await source.folders(const ['no such folder']), isEmpty);
    });

    test('names the same folders when asked again', () async {
      expect((await walk()).keys, (await walk()).keys);
    });

    test('notifies of a change, and those who stay alone', () async {
      var heard = 0;
      void listener() => heard++;
      source.addListener(listener);
      await subject.change();
      await pumpEventQueue();
      expect(heard, greaterThan(0));
      source.removeListener(listener);
      heard = 0;
      await subject.change();
      await pumpEventQueue();
      expect(heard, 0);
    });
  }
}
