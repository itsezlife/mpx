import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';
import 'package:mpx_ui/testing.dart';

import 'library_picker_test.dart' show gridLabels, stateLabels;

const LibraryAlbumId _trip = LibraryAlbumId('trip');

FakeMediaLibrary _libraryOf(int assets) => FakeMediaLibrary(assets: assets)
  ..addAlbum(_trip, title: 'Trip', assets: [FakeMediaLibrary.assetAt(0).id]);

void main() {
  group('a choice of its own', () {
    late FakeMediaLibrary library;
    late LibraryAlbumChoice choice;
    late int told;

    setUp(() {
      library = _libraryOf(5);
      told = 0;
      choice = LibraryAlbumChoice(library)..addListener(() => told++);
    });
    tearDown(() async {
      choice.dispose();
      await library.dispose();
    });

    test('reads nothing by itself; a reload starts at the first '
        'album', () async {
      await pumpEventQueue();
      expect((choice.albums, choice.selected, told), (null, null, 0));
      expect(library.requestAccessCalls, 0);
      await choice.reload();
      expect(choice.albums, hasLength(2));
      expect(choice.selected?.id, FakeMediaLibrary.allMedia);
      expect(told, 1);
    });

    test('keeps the album chosen over a reload, and tells nothing when '
        'nothing changed', () async {
      await choice.reload();
      choice.choose(choice.albums!.last);
      expect(choice.selected?.id, _trip);
      expect(told, 2);
      choice.choose(choice.albums!.last);
      await choice.reload();
      expect(choice.selected?.id, _trip);
      expect(told, 2);
    });

    test('takes no album the library does not have', () async {
      final album = (await library.albums()).last;
      choice.choose(album);
      expect(choice.selected, isNull);
      await choice.reload();
      choice.choose(
        const LibraryAlbum(
          id: LibraryAlbumId('other'),
          kind: LibraryAlbumKind.user,
          title: 'Other',
          count: 1,
        ),
      );
      expect(choice.selected?.id, FakeMediaLibrary.allMedia);
    });

    test('has no albums while the library may not be read, and the same '
        'ones after', () async {
      await choice.reload();
      choice.choose(choice.albums!.last);
      told = 0;
      library.setAccess(LibraryAccess.denied);
      expect((choice.albums, choice.selected, told), (null, null, 1));
      library.setAccess(LibraryAccess.full);
      expect(choice.selected?.id, _trip);
      expect(told, 2);
    });

    test('a reset forgets, also a reading on its way', () async {
      final reading = choice.reload();
      choice.reset();
      await reading;
      expect((choice.albums, told), (null, 0));
      await choice.reload();
      choice.reset();
      expect((choice.albums, choice.selected, told), (null, null, 2));
    });
  });

  testWidgets('a header outside the picker follows the same choice: read, '
      'chosen, another library, the picker gone', (tester) async {
    final first = _libraryOf(5);
    final second = _libraryOf(9);
    final choices = {
      first: LibraryAlbumChoice(first),
      second: LibraryAlbumChoice(second),
    };
    final clock = PlaybackClock(ticks: ManualPlaybackTickSource());
    final scope = AssetCacheScope(producer: FakeAssetProducer(), clock: clock);
    addTearDown(() async {
      for (final choice in choices.values) {
        choice.dispose();
      }
      scope.dispose();
      clock.dispose();
      await first.dispose();
      await second.dispose();
    });

    // The header is built before the picker and hears of it from outside, so
    // a notice given during a build would throw here.
    Future<void> pump(FakeMediaLibrary library, {bool picker = true}) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(800, 600)),
            child: AssetCacheProvider(
              scope: scope,
              child: unthemedHost(
                Column(
                  children: [
                    _Header(choice: choices[library]!),
                    if (picker)
                      Expanded(
                        child: LibraryPicker(
                          library: library,
                          selection: OrderedPickerSelection(),
                          labels: gridLabels,
                          stateLabels: stateLabels,
                          albumChoice: choices[library],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    String header() => tester
        .widget<SizedBox>(find.byKey(const ValueKey('header')))
        .child!
        .toString();
    LibraryAlbumId? shown() =>
        tester.state<LibraryPickerState>(find.byType(LibraryPicker)).album?.id;

    await pump(first);
    expect(find.byType(LibraryAlbumSwitcher), findsNothing);
    expect(header(), contains('all 5 of 2'));

    final choice = choices[first]!;
    choice.choose(choice.albums!.last);
    await tester.pump();
    expect(header(), contains('trip 1 of 2'));
    expect(shown(), _trip);

    await pump(second);
    expect(header(), contains('all 9 of 2'));
    expect(shown(), FakeMediaLibrary.allMedia);

    // The choice is the host's: it stands without a picker, and the next
    // one shows its album.
    await pump(first);
    expect(shown(), _trip);
    await pump(first, picker: false);
    expect(header(), contains('trip 1 of 2'));
  });

  test('the pages answer for an item by its id, once read', () async {
    final library = _libraryOf(5);
    addTearDown(library.dispose);
    final album = (await library.albums()).first;
    final pages = LibraryPages(library: library, album: album);
    addTearDown(pages.dispose);
    final asset = FakeMediaLibrary.assetAt(3);
    expect(pages.assetOf(asset.id), isNull);
    pages.assetAt(0);
    await pumpEventQueue();
    expect(pages.assetOf(asset.id), asset);
    expect(pages.assetOf(const LibraryAssetId('other')), isNull);
  });
}

/// A header that says what [choice] answers.
class _Header extends StatelessWidget {
  const _Header({required this.choice});

  final LibraryAlbumChoice choice;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: choice,
    builder: (context, _) => SizedBox(
      key: const ValueKey('header'),
      height: 20,
      child: Text(switch (choice.selected) {
        final album? =>
          '${album.id.value} ${album.count} of ${choice.albums!.length}',
        null => 'none',
      }, style: const TextStyle(fontSize: 10)),
    ),
  );
}
