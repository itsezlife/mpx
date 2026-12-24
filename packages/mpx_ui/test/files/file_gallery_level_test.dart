import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';
import 'package:mpx_ui/testing.dart';

import '../library/library_picker_test.dart' show gridLabels, stateLabels;
import 'file_browser_harness.dart';

const LibraryAlbumId _trip = LibraryAlbumId('trip');

FilePick _pick(int index) => FilePick.asset(FakeMediaLibrary.assetAt(index));

Finder _cell(int index) => find.byKey(
  ValueKey<MediaKey>(LibraryKeys.libraryKeyOf(FakeMediaLibrary.assetAt(index))),
);

final Finder _switcher = find.byKey(const ValueKey('mpx-album-switcher'));

/// A browser with a header of its own over a fake media library, in a
/// 390 x 800 window: the title and back above, the shown level below, the
/// gallery level drawn by [FileGalleryLevel].
final class _Host {
  _Host({
    int assets = 30,
    LibraryAccess access = LibraryAccess.full,
    LibraryAccess grantOnRequest = LibraryAccess.full,
  }) : library = FakeMediaLibrary(
         assets: assets,
         access: access,
         grantOnRequest: grantOnRequest,
       ) {
    library.addAlbum(
      _trip,
      title: 'Trip',
      assets: [for (var i = 0; i < 4; i++) FakeMediaLibrary.assetAt(i).id],
    );
  }

  final FakeMediaLibrary library;
  final FakeFileSource source = FakeFileSource()..addRoot(gallery);
  late final LibraryAlbumChoice albums = LibraryAlbumChoice(library);
  final List<FileBrowserEvent> events = [];
  FileBrowserSelection selection = OrderedFileSelection();
  late final FileBrowserController browser;

  List<FilePick> get picks => selection.picks;

  List<(FilePick, FileRefusal)> get refusals => [
    for (final event in events)
      if (event case FileBrowserEvent$Refused(:final pick, :final reason))
        (pick, reason),
  ];

  Future<void> pump(
    WidgetTester tester, {
    FileBrowserPolicy policy = FileBrowserPolicy.$Android,
    LibraryGridPolicy grid = LibraryGridPolicy.$Android,
    FileFilter filter = const FileFilter.any(),
    bool singleSelect = false,
    bool ownHeader = true,
    LibraryPickerStatusBuilder? statusBuilder,
  }) async {
    tester.view
      ..physicalSize = const Size(390, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final clock = PlaybackClock(ticks: ManualPlaybackTickSource());
    final scope = AssetCacheScope(producer: FakeAssetProducer(), clock: clock);
    browser = FileBrowserController(
      source: source,
      intake: FakeFileIntake(),
      selection: selection,
      policy: policy,
      filter: filter,
      singleSelect: singleSelect,
      onEvent: events.add,
    );
    addTearDown(() async {
      browser.dispose();
      albums.dispose();
      scope.dispose();
      clock.dispose();
      await library.dispose();
    });
    final body = ListenableBuilder(
      listenable: Listenable.merge([browser.levels, browser.change]),
      // As the browser's list does, a level is drawn until it has given way.
      builder: (context, _) => Column(
        children: [
          SizedBox(
            height: 56,
            child: Row(
              children: [
                GestureDetector(
                  key: const ValueKey('back'),
                  behavior: HitTestBehavior.opaque,
                  onTap: browser.back,
                  child: const SizedBox.square(dimension: 48),
                ),
                if (ownHeader && browser.level is FileBrowserLevel$Gallery)
                  Expanded(
                    child: FileGalleryTitle(
                      albums: albums,
                      labels: stateLabels,
                      policy: grid,
                      child: const Text('Gallery'),
                    ),
                  )
                else
                  const Text('Files'),
              ],
            ),
          ),
          Expanded(
            child: switch ((browser.level, browser.change.value?.from)) {
              (FileBrowserLevel$Gallery(), _) ||
              (_, FileBrowserLevel$Gallery()) => FileGalleryLevel(
                controller: browser,
                library: library,
                albums: ownHeader ? albums : null,
                labels: gridLabels,
                stateLabels: stateLabels,
                policy: grid,
                statusBuilder: statusBuilder,
              ),
              _ => const SizedBox.expand(key: ValueKey('root')),
            },
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(390, 800)),
          child: AssetCacheProvider(
            scope: scope,
            // A host that gives no text root: every surface sets its own.
            child: unthemedHost(
              Navigator(
                onGenerateRoute: (_) => PageRouteBuilder<void>(
                  pageBuilder: (context, _, _) => body,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// Opens the gallery root and lets the level change end.
  Future<void> enter(WidgetTester tester) async {
    browser.open(gallery);
    await settle(tester);
  }

  static Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expectThemedText(tester, within: find.byType(FileGalleryLevel));
    expectThemedText(tester, within: find.byType(FileGalleryTitle));
  }
}

/// A host's selection that holds one thing no pick can name, picked first.
final class _WithOneElsewhere implements FileBrowserSelection {
  final OrderedFileSelection _files = OrderedFileSelection();

  @override
  List<FilePick> get picks => _files.picks;

  @override
  bool get isEmpty => false;

  @override
  bool contains(FilePick pick) => _files.contains(pick);

  @override
  int? orderOf(FilePick pick) => switch (_files.orderOf(pick)) {
    final order? => order + 1,
    null => null,
  };

  @override
  FileRefusal? refusalOf(FilePick pick) => _files.refusalOf(pick);

  @override
  FileToggle toggle(FilePick pick) => _files.toggle(pick);

  @override
  void addListener(VoidCallback listener) => _files.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _files.removeListener(listener);
}

Offset _checkOf(WidgetTester tester, int index) =>
    tester.getRect(_cell(index)).topRight + const Offset(-15, 15);

void main() {
  testWidgets('the gallery root enters the grid under the host header, and '
      'back leaves it', (tester) async {
    final h = _Host();
    await h.pump(tester);
    expect(find.byType(LibraryGrid), findsNothing);
    await h.enter(tester);
    expect(find.byType(LibraryGrid), findsOneWidget);
    expect(
      tester.getRect(find.byType(LibraryGrid)).top,
      56,
      reason: 'the grid has no header of its own',
    );
    await tester.tap(find.byKey(const ValueKey('back')));
    await _Host.settle(tester);
    expect(find.byType(LibraryGrid), findsNothing);
    expect(h.browser.level, isA<FileBrowserLevel$Root>());
  });

  group('picks', () {
    testWidgets('a tap on the picture and one on the check both toggle the '
        'item, as a file', (tester) async {
      for (final (policy, grid) in [
        (FileBrowserPolicy.$Android, LibraryGridPolicy.$Android),
        (FileBrowserPolicy.$IOS, LibraryGridPolicy.$IOS),
      ]) {
        final h = _Host();
        await h.pump(tester, policy: policy, grid: grid);
        await h.enter(tester);
        await tester.tap(_cell(4));
        await tester.tapAt(_checkOf(tester, 1));
        await tester.pump();
        expect(h.picks, [_pick(4), _pick(1)]);
        expect(find.byType(PickerViewer), findsNothing);
        await tester.tap(_cell(4));
        await tester.pump();
        expect(h.picks, [_pick(1)]);
        await _Host.settle(tester);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a burst of taps toggles once each', (tester) async {
      final h = _Host();
      await h.pump(tester);
      await h.enter(tester);
      for (var i = 0; i < 5; i++) {
        await tester.tap(_cell(0));
      }
      await tester.pump();
      expect(h.picks, [_pick(0)]);
      await _Host.settle(tester);
    });

    testWidgets('are one selection with the files, numbered in its order', (
      tester,
    ) async {
      final h = _Host();
      await h.pump(tester);
      h.browser.tap(fileNamed('a.txt'));
      await h.enter(tester);
      await tester.tap(_cell(2));
      await _Host.settle(tester);
      expect(h.picks, [FilePick.file(fileNamed('a.txt')), _pick(2)]);
      expect(tester.widget<LibraryGridCell>(_cell(2)).order, 2);
      h.browser.back();
      await _Host.settle(tester);
      h.browser.tap(fileNamed('b.txt'));
      expect(h.picks, hasLength(3));
      await h.enter(tester);
      expect(tester.widget<LibraryGridCell>(_cell(2)).order, 2);
    });

    testWidgets('are numbered by the selection, which may hold more than it '
        'can name', (tester) async {
      final h = _Host()..selection = _WithOneElsewhere();
      await h.pump(tester);
      await h.enter(tester);
      await tester.tap(_cell(2));
      await _Host.settle(tester);
      expect(h.picks, [_pick(2)]);
      expect(tester.widget<LibraryGridCell>(_cell(2)).order, 2);
    });

    testWidgets('a long press and a drag take the cells crossed', (
      tester,
    ) async {
      final h = _Host();
      await h.pump(tester);
      await h.enter(tester);
      final finger = await tester.startGesture(tester.getCenter(_cell(3)));
      await tester.pump(const Duration(milliseconds: 600));
      await finger.moveTo(tester.getCenter(_cell(5)));
      await finger.up();
      await _Host.settle(tester);
      expect(h.picks, [_pick(3), _pick(4), _pick(5)]);
    });

    testWidgets('a swipe begun on a selected item lets the cells go', (
      tester,
    ) async {
      final h = _Host();
      await h.pump(tester);
      await h.enter(tester);
      for (final index in [3, 4, 5]) {
        await tester.tap(_cell(index));
      }
      await tester.pump();
      final finger = await tester.startGesture(tester.getCenter(_cell(3)));
      await tester.pump(const Duration(milliseconds: 600));
      await finger.moveTo(tester.getCenter(_cell(4)));
      await finger.up();
      await _Host.settle(tester);
      expect(h.picks, [_pick(5)]);
    });

    testWidgets('do nothing while the level change runs, nor does a swipe '
        'begun in it', (tester) async {
      final h = _Host()..selection.toggle(_pick(5));
      await h.pump(
        tester,
        policy: FileBrowserPolicy.$IOS,
        grid: LibraryGridPolicy.$IOS,
      );
      h.browser.open(gallery);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(h.browser.change.value, isNotNull);
      for (var i = 0; i < 3; i++) {
        await tester.tap(_cell(0), warnIfMissed: false);
      }
      final finger = await tester.startGesture(tester.getCenter(_cell(3)));
      await finger.moveBy(const Offset(20, 0));
      await tester.pump(const Duration(milliseconds: 400));
      expect(h.browser.change.value, isNull);
      await finger.moveTo(tester.getCenter(_cell(5)));
      await finger.up();
      await _Host.settle(tester);
      expect(h.picks, [_pick(5)]);
      await tester.tap(_cell(0));
      expect(h.picks, [_pick(5), _pick(0)]);
      await _Host.settle(tester);
    });

    testWidgets('opened for one file, the first tap delivers the item and a '
        'burst delivers no more', (tester) async {
      final h = _Host();
      await h.pump(tester, singleSelect: true);
      await h.enter(tester);
      for (final index in [2, 2, 3]) {
        await tester.tap(_cell(index));
      }
      await _Host.settle(tester);
      expect(h.events.whereType<FileBrowserEvent$Delivered>().single.picks, [
        _pick(2),
      ]);
      expect(h.picks, isEmpty);
    });

    testWidgets('opened for one file, a swipe over the cells delivers '
        'nothing', (tester) async {
      final h = _Host();
      await h.pump(
        tester,
        policy: FileBrowserPolicy.$IOS,
        grid: LibraryGridPolicy.$IOS,
        singleSelect: true,
      );
      await h.enter(tester);
      await tester.drag(_cell(1), const Offset(150, 0));
      await _Host.settle(tester);
      expect(h.events, isEmpty);
    });

    testWidgets('an item deleted on the device leaves the selection, the '
        'files stay', (tester) async {
      final h = _Host();
      await h.pump(tester);
      h.browser.tap(fileNamed('a.txt'));
      await h.enter(tester);
      await tester.tap(_cell(0));
      await tester.tap(_cell(1));
      h.library.remove({FakeMediaLibrary.assetAt(0).id});
      await _Host.settle(tester);
      expect(h.picks, [FilePick.file(fileNamed('a.txt')), _pick(1)]);
      expect(h.refusals, isEmpty);
    });
  });

  group('refusals', () {
    testWidgets('are told once an attempt, with the reason of the browser, '
        'and dim the cells', (tester) async {
      final h = _Host()..selection = OrderedFileSelection(cap: 1);
      await h.pump(tester, filter: const FileFilter.images());
      await h.enter(tester);
      expect(tester.widget<LibraryGridCell>(_cell(3)).dimmed, isTrue);
      expect(tester.widget<LibraryGridCell>(_cell(0)).dimmed, isFalse);
      await tester.tap(_cell(3)); // a video
      await tester.tap(_cell(0));
      await tester.pump();
      await tester.tapAt(_checkOf(tester, 1));
      await _Host.settle(tester);
      expect(h.refusals, [
        (_pick(3), const FileRefusal.filtered()),
        (_pick(1), const FileRefusal.cap()),
      ]);
      expect(h.picks, [_pick(0)]);
    });

    testWidgets("shake as the grid's policy says, from the picture too", (
      tester,
    ) async {
      final haptics = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final h = _Host();
      await h.pump(
        tester,
        policy: FileBrowserPolicy.$IOS,
        grid: LibraryGridPolicy.$IOS.copyWith(errorHaptic: true),
        filter: const FileFilter.audio(),
      );
      await h.enter(tester);
      await tester.tap(_cell(0));
      await _Host.settle(tester);
      expect(haptics, ['HapticFeedbackType.heavyImpact']);
      expect(h.refusals, hasLength(1));
    });
  });

  group('the album switcher', () {
    testWidgets('takes the title once the albums are read, and chooses the '
        'album of the grid', (tester) async {
      final h = _Host();
      await h.pump(tester);
      h.browser.open(gallery);
      await tester.pump();
      expect(find.text('Gallery'), findsOneWidget);
      await _Host.settle(tester);
      expect(find.text('Gallery'), findsNothing);
      expect(tester.getRect(_switcher).bottom, lessThanOrEqualTo(56));
      expect(find.text('All media'), findsOneWidget);
      await tester.tap(_switcher);
      await _Host.settle(tester);
      await tester.tap(find.byKey(const ValueKey('mpx-album-trip')));
      await _Host.settle(tester);
      expect(find.text('Trip'), findsOneWidget);
      expect(_cell(3), findsOneWidget);
      expect(_cell(4), findsNothing);
    });

    testWidgets('starts anew at each visit', (tester) async {
      final h = _Host();
      await h.pump(tester);
      await h.enter(tester);
      h.albums.choose(h.albums.albums!.last);
      await _Host.settle(tester);
      expect(h.albums.selected?.id, _trip);
      h.browser.back();
      await _Host.settle(tester);
      expect(h.albums.albums, isNull);
      expect(h.albums.selected, isNull);
      await h.enter(tester);
      expect(h.albums.selected?.id, FakeMediaLibrary.allMedia);
    });

    testWidgets('sits over the grid for a host without a header', (
      tester,
    ) async {
      final h = _Host();
      await h.pump(tester, ownHeader: false);
      await h.enter(tester);
      expect(
        find.descendant(of: find.byType(FileGalleryLevel), matching: _switcher),
        findsOneWidget,
      );
    });
  });

  group('access', () {
    testWidgets('is asked for on the level, never at the root', (tester) async {
      final h = _Host(
        access: LibraryAccess.notDetermined,
        grantOnRequest: LibraryAccess.denied,
      );
      await h.pump(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(h.library.requestAccessCalls, 0);
      expect(find.text('Access to media'), findsNothing);
      await h.enter(tester);
      expect(h.library.requestAccessCalls, 1);
      expect(find.text('Access to media'), findsOneWidget);
      expect(find.text('Gallery'), findsOneWidget, reason: 'no album to name');
      expect(
        find.byKey(const ValueKey('mpx-denied-camera')),
        findsNothing,
        reason: 'no camera here',
      );
      h.browser.back();
      await _Host.settle(tester);
      expect(find.text('Access to media'), findsNothing);
      expect(find.byKey(const ValueKey('root')), findsOneWidget);
    });

    testWidgets('taken away and given back, the title follows', (tester) async {
      final h = _Host();
      await h.pump(tester);
      await h.enter(tester);
      expect(_switcher, findsOneWidget);
      h.library.setAccess(LibraryAccess.denied);
      await _Host.settle(tester);
      expect(_switcher, findsNothing);
      expect(find.text('Gallery'), findsOneWidget);
      h.library.setAccess(LibraryAccess.partial);
      await _Host.settle(tester);
      expect(_switcher, findsOneWidget);
      expect(find.byKey(const ValueKey('mpx-partial-banner')), findsOneWidget);
    });

    testWidgets('its states are the host\'s where it draws them', (
      tester,
    ) async {
      LibraryPickerStatus? last;
      final h = _Host(assets: 0, access: LibraryAccess.denied);
      await h.pump(
        tester,
        statusBuilder: (context, status) {
          last = status;
          return Text(switch (status) {
            LibraryPickerDenied() => 'host denied',
            LibraryPickerRestricted() => 'host restricted',
            LibraryPickerEmpty() => 'host empty',
            LibraryPickerNotAllowed() => 'host not allowed',
            LibraryPickerUndetermined() || LibraryPickerLoading() => '',
            LibraryPickerFailed() => 'host failed',
          });
        },
      );
      await h.enter(tester);
      expect(find.text('host denied'), findsOneWidget);
      expect(find.text('Access to media'), findsNothing);
      expect((last! as LibraryPickerDenied).onCamera, isNull);
      await (last! as LibraryPickerDenied).ask();
      expect(h.library.openSettingsCalls, 1);
      h.library.setAccess(LibraryAccess.restricted);
      await _Host.settle(tester);
      expect(find.text('host restricted'), findsOneWidget);
      h.library.setAccess(LibraryAccess.full);
      await _Host.settle(tester);
      expect(find.text('host empty'), findsOneWidget);
      expect(find.text('Gallery'), findsNothing, reason: 'albums are read');
    });
  });
}
