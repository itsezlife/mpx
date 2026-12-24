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
  testWidgets('a header outside the picker follows its albums: read, chosen, '
      'the library replaced, the picker gone', (tester) async {
    final first = _libraryOf(5);
    final second = _libraryOf(9);
    final choice = LibraryAlbumChoice();
    final clock = PlaybackClock(ticks: ManualPlaybackTickSource());
    final scope = AssetCacheScope(producer: FakeAssetProducer(), clock: clock);
    addTearDown(() async {
      choice.dispose();
      scope.dispose();
      clock.dispose();
      await first.dispose();
      await second.dispose();
    });

    // The header is built before the picker and hears of it from outside, so
    // a notice given during a build would throw here.
    Future<void> pump(FakeMediaLibrary? library) async {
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
                    _Header(choice: choice),
                    if (library != null)
                      Expanded(
                        child: LibraryPicker(
                          library: library,
                          selection: OrderedPickerSelection(),
                          labels: gridLabels,
                          stateLabels: stateLabels,
                          albumChoice: choice,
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

    await pump(first);
    expect(find.byType(LibraryAlbumSwitcher), findsNothing);
    expect(header(), contains('all 5 of 2'));

    choice.choose(choice.albums!.last);
    await tester.pump();
    expect(header(), contains('trip 1 of 2'));

    await pump(second);
    expect(header(), contains('all 9 of 2'));

    await pump(null);
    expect(header(), contains('none'));
    choice.choose(await first.albums().then((albums) => albums.first));
    expect(choice.selected, isNull);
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
