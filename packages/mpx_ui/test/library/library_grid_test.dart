import 'dart:ui' show CheckedState;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';
import 'package:mpx_ui/testing.dart';

const _labels = LibraryGridLabels(
  highQuality: 'HD',
  photo: 'Photo',
  video: 'Video',
  open: 'Open',
  select: 'Select',
);

MediaKey _key(int index) =>
    LibraryKeys.libraryKeyOf(FakeMediaLibrary.assetAt(index));

void main() {
  late FakeMediaLibrary library;
  late LibraryAlbum album;
  late AssetCacheScope scope;
  late PlaybackClock clock;
  late OrderedPickerSelection selection;
  late List<(MediaKey, PickerRefusal)> refusals;
  late List<int> opened;

  setUp(() async {
    library = FakeMediaLibrary(assets: 10000);
    album = (await library.albums()).single;
    clock = PlaybackClock(ticks: ManualPlaybackTickSource());
    scope = AssetCacheScope(producer: FakeAssetProducer(), clock: clock);
    selection = OrderedPickerSelection();
    refusals = [];
    opened = [];
  });

  tearDown(() async {
    scope.dispose();
    clock.dispose();
    await library.dispose();
  });

  Future<void> pumpGrid(
    WidgetTester tester, {
    LibraryGridPolicy policy = LibraryGridPolicy.$Android,
    PickerSelection? picker,
    CameraSlotBuilder? camera,
    TextDirection direction = TextDirection.ltr,
    ScrollController? controller,
    bool highQuality = false,
    LibraryGridLookup? lookup,
    double bottomInset = 0,
    double? gridHeight,
  }) async {
    tester.view
      ..physicalSize = const Size(390, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Directionality(
        textDirection: direction,
        child: AssetCacheProvider(
          scope: scope,
          child: unthemedHost(
            Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(padding: EdgeInsets.only(bottom: bottomInset)),
                child: _Tall(
                  height: gridHeight,
                  child: LibraryGrid(
                    library: library,
                    album: album,
                    selection: picker ?? selection,
                    labels: _labels,
                    policy: policy,
                    cameraSlotBuilder: camera,
                    controller: controller,
                    lookup: lookup,
                    onRefused: (key, reason) => refusals.add((key, reason)),
                    onOpen: (asset, index) => opened.add(index),
                    highQuality: highQuality,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expectThemedText(tester);
  }

  Finder cell(int index) => find.byKey(ValueKey(_key(index)));

  Future<void> tapCheck(WidgetTester tester, int index) async {
    final directional = Directionality.of(tester.element(cell(index)));
    final corner = directional == TextDirection.rtl
        ? tester.getTopLeft(cell(index)) + const Offset(12, 12)
        : tester.getTopRight(cell(index)) + const Offset(-12, 12);
    await tester.tapAt(corner);
    await tester.pump();
  }

  LibraryGridState state(WidgetTester tester) =>
      tester.state<LibraryGridState>(find.byType(LibraryGrid));

  testWidgets('over 10 000 assets only the pages near the viewport load', (
    tester,
  ) async {
    await pumpGrid(tester);
    expect(cell(0), findsOneWidget);
    final reads = state(tester).pages.pageReads;
    expect(reads, inInclusiveRange(1, 2));
    expect(cell(400), findsNothing);
    expect(state(tester).pages.total, 10000);
  });

  testWidgets('the bottom padding of the host bars keeps the last row clear '
      'of them', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await pumpGrid(tester, controller: controller, bottomInset: 120);
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    await tester.pump();
    final last = tester.getRect(cell(9999));
    expect(
      last.bottom,
      closeTo(800 - 120 - LibraryGridPolicy.$Android.padding, 0.5),
    );
  });

  testWidgets('a check tap toggles and shows the order number', (tester) async {
    await pumpGrid(tester);
    await tapCheck(tester, 4);
    await tapCheck(tester, 1);
    expect(selection.keys, [_key(4), _key(1)]);
    expect(
      find.descendant(of: cell(1), matching: find.text('2')),
      findsOneWidget,
    );
    await tapCheck(tester, 4);
    expect(
      find.descendant(of: cell(1), matching: find.text('1')),
      findsOneWidget,
      reason: 're-numbered',
    );
  });

  testWidgets('a picture tap opens it', (tester) async {
    await pumpGrid(tester);
    await tester.tap(cell(2));
    expect(opened, [2]);
    expect(selection.keys, isEmpty);
  });

  testWidgets('refusals reach the host: the gate and the cap', (tester) async {
    final capped = OrderedPickerSelection(
      cap: 1,
      gate: (key) => key == _key(3) ? PickerRefusal.kind : null,
    );
    await pumpGrid(tester, picker: capped);
    await tapCheck(tester, 3);
    await tapCheck(tester, 0);
    await tapCheck(tester, 1);
    expect(capped.keys, [_key(0)]);
    expect(refusals, [
      (_key(3), PickerRefusal.kind),
      (_key(1), PickerRefusal.cap),
    ]);
    final dimmed = tester.widget<LibraryGridCell>(cell(1));
    expect(dimmed.dimmed, isTrue);
  });

  testWidgets(r'$Android swipe: long press, then drag over cells', (
    tester,
  ) async {
    await pumpGrid(tester);
    final gesture = await tester.startGesture(tester.getCenter(cell(0)));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await gesture.moveTo(tester.getCenter(cell(4)));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(selection.keys, [for (var i = 0; i <= 4; i++) _key(i)]);

    // Starting on a selected cell deselects every cell crossed.
    final back = await tester.startGesture(tester.getCenter(cell(1)));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await back.moveTo(tester.getCenter(cell(3)));
    await tester.pump();
    await back.up();
    await tester.pump();
    expect(selection.keys, [_key(0), _key(4)]);
  });

  testWidgets('the swipe\'s edge auto-scroll moves the list as a user '
      'scroll: the host\'s position sees each step, past the start too', (
    tester,
  ) async {
    final controller = _RecordingController();
    addTearDown(controller.dispose);
    await pumpGrid(tester, controller: controller);
    final gesture = await tester.startGesture(tester.getCenter(cell(0)));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    // Deep in the bottom edge band: forward steps of up to 40 ($Android: half
    // the finger's depth in the 80 band).
    await gesture.moveTo(const Offset(100, 795));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final forward = [...controller.offsets];
    expect(forward, isNotEmpty);
    for (final dy in forward) {
      // A drag's offset: the content moves up for a forward scroll.
      expect(dy, inInclusiveRange(-40, 0));
    }
    expect(controller.position.pixels, -forward.reduce((a, b) => a + b));
    // Back at the top edge: steps back, past the start as well.
    controller.offsets.clear();
    await gesture.moveTo(const Offset(100, 2));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(controller.offsets, isNotEmpty);
    expect(controller.offsets.every((dy) => dy > 0), isTrue);
    expect(controller.position.pixels, 0);
    expect(
      controller.offsets.reduce((a, b) => a + b),
      greaterThan(-forward.reduce((a, b) => a + b)),
      reason: 'it keeps asking past the start, for a host to take',
    );
    await gesture.up();
    await tester.pump();
    expect(
      controller.position.userScrollDirection,
      ScrollDirection.idle,
      reason: 'the scroll ends with the swipe',
    );
  });

  testWidgets('the edge bands are on the grid\'s part on screen: a grid '
      'reaching below the screen auto-scrolls at the screen\'s bottom', (
    tester,
  ) async {
    final controller = _RecordingController();
    addTearDown(controller.dispose);
    // 800 high screen, a 1400 high grid from its top (a sheet not raised).
    await pumpGrid(tester, controller: controller, gridHeight: 1400);
    final gesture = await tester.startGesture(tester.getCenter(cell(0)));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await gesture.moveTo(const Offset(100, 798));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(controller.offsets, isNotEmpty);
    expect(controller.offsets.every((dy) => dy < 0), isTrue);
    await gesture.up();
    await tester.pump();
  });

  testWidgets(r'$Android swipe: dragging back gives the cells left behind '
      'their state from before the drag', (tester) async {
    await pumpGrid(tester);
    await tapCheck(tester, 3);
    final gesture = await tester.startGesture(tester.getCenter(cell(0)));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await gesture.moveTo(tester.getCenter(cell(5)));
    await tester.pump();
    expect(selection.keys.toSet(), {for (var i = 0; i <= 5; i++) _key(i)});

    await gesture.moveTo(tester.getCenter(cell(2)));
    await tester.pump();
    expect(selection.keys, [_key(3), _key(0), _key(1), _key(2)]);

    // Back over the start: only the pressed cell keeps its new state.
    await gesture.moveTo(tester.getCenter(cell(0)));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(selection.keys, [_key(3), _key(0)]);
  });

  testWidgets(r'$Android swipe: a deselecting drag dragged back selects '
      'again what it had deselected', (tester) async {
    await pumpGrid(tester);
    for (var i = 0; i <= 4; i++) {
      await tapCheck(tester, i);
    }
    final gesture = await tester.startGesture(tester.getCenter(cell(1)));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await gesture.moveTo(tester.getCenter(cell(4)));
    await tester.pump();
    expect(selection.keys, [_key(0)]);
    await gesture.moveTo(tester.getCenter(cell(2)));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(selection.keys, [_key(0), _key(3), _key(4)]);
  });

  testWidgets('an order of three digits steps the number down to fit its '
      'check', (tester) async {
    for (var i = 0; i < 100; i++) {
      selection.toggle(_key(i));
    }
    await pumpGrid(tester, controller: ScrollController());
    final grid = tester.state<LibraryGridState>(find.byType(LibraryGrid));
    expect(grid.pages.total, 10000);
    await tester.drag(find.byType(LibraryGrid), const Offset(0, -3500));
    await tester.pumpAndSettle();
    final number = find.descendant(of: cell(99), matching: find.text('100'));
    expect(number, findsOneWidget);
    final style = tester.widget<Text>(number).style!;
    expect(style.fontSize, 10);
    expect(
      tester.getSize(number).width,
      lessThanOrEqualTo(LibraryCheckStyle.$Android.extent),
    );
    expectThemedText(tester);
  });

  testWidgets(r'$IOS swipe: a horizontal pan selects', (tester) async {
    await pumpGrid(tester, policy: LibraryGridPolicy.$IOS);
    final start = tester.getCenter(cell(1));
    expect(start.dx, greaterThan(44));
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(10, 0));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(cell(2)));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(selection.keys, [_key(1), _key(2)]);
  });

  testWidgets(r'$IOS: a second tap on one check within half a second is the '
      'same tap; another check, and a later tap, count', (tester) async {
    await pumpGrid(tester, policy: LibraryGridPolicy.$IOS);
    for (var i = 0; i < 5; i++) {
      await tapCheck(tester, 1);
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(selection.keys, [_key(1)]);
    await tapCheck(tester, 2);
    expect(selection.keys, [_key(1), _key(2)]);
    await tester.pump(const Duration(milliseconds: 500));
    await tapCheck(tester, 1);
    expect(selection.keys, [_key(2)]);
  });

  testWidgets(r'$Android: every tap on a check counts', (tester) async {
    await pumpGrid(tester);
    await tapCheck(tester, 1);
    await tapCheck(tester, 1);
    expect(selection.keys, isEmpty);
  });

  testWidgets('a swipe past the cap says so once, the next one again', (
    tester,
  ) async {
    await pumpGrid(
      tester,
      policy: LibraryGridPolicy.$IOS,
      picker: OrderedPickerSelection(cap: 1),
    );
    Future<void> swipe() async {
      final gesture = await tester.startGesture(tester.getCenter(cell(1)));
      await gesture.moveBy(const Offset(10, 0));
      await gesture.moveTo(tester.getCenter(cell(2)));
      await gesture.moveTo(tester.getCenter(cell(5)));
      await gesture.moveTo(tester.getCenter(cell(8)));
      await tester.pump();
      await gesture.up();
      await tester.pump();
    }

    await swipe();
    expect(refusals.map((r) => r.$2), [PickerRefusal.cap]);
    // The one selected lets go, and the next swipe reaches the cap anew.
    await tapCheck(tester, 1);
    await swipe();
    expect(refusals.map((r) => r.$2), [PickerRefusal.cap, PickerRefusal.cap]);
  });

  testWidgets(r'$IOS swipe fails when it moves vertically first', (
    tester,
  ) async {
    await pumpGrid(tester, policy: LibraryGridPolicy.$IOS);
    final gesture = await tester.startGesture(tester.getCenter(cell(1)));
    await gesture.moveBy(const Offset(0, 6));
    await tester.pump();
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(selection.keys, isEmpty);
  });

  testWidgets(r'$IOS swipe does not start in the leading 44 points', (
    tester,
  ) async {
    await pumpGrid(tester, policy: LibraryGridPolicy.$IOS);
    final gesture = await tester.startGesture(
      tester.getTopLeft(cell(0)) + const Offset(20, 60),
    );
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(selection.keys, isEmpty);
  });

  testWidgets('library changes keep the selection', (tester) async {
    await pumpGrid(tester);
    await tapCheck(tester, 0);
    library.insert([
      const LibraryAsset(
        id: LibraryAssetId('fresh'),
        kind: LibraryAssetKind.photo,
      ),
    ]);
    await tester.pump();
    await tester.pump();
    expect(state(tester).pages.total, 10001);
    expect(selection.orderOf(_key(0)), 1);
    expect(
      find.descendant(of: cell(0), matching: find.text('1')),
      findsOneWidget,
    );
  });

  testWidgets('the camera slot holds the leading top, hears when it is '
      'off screen, and does not pause for it', (tester) async {
    final signals = <CameraSlotSignals>[];
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await pumpGrid(
      tester,
      controller: controller,
      camera: (context, value) {
        value.addListener(() => signals.add(value.value));
        return const SizedBox.expand(key: ValueKey('camera'));
      },
    );
    final slot = tester.getRect(find.byKey(const ValueKey('camera')));
    final first = tester.getRect(cell(0));
    expect(slot.left, lessThan(first.left));
    expect(slot.height, greaterThan(first.height * 2));
    // Scrolled away and back, again and again: the slot hears it is off
    // screen, but the camera never pauses for it (a pause closes the
    // camera, and opening it again blocks the app's frames).
    for (var i = 0; i < 4; i++) {
      controller.jumpTo(600);
      await tester.pump();
      expect(signals.last.onScreen, isFalse);
      controller.jumpTo(0);
      await tester.pump();
    }
    expect(signals.map((s) => s.shouldPause), everyElement(isFalse));
    expectThemedText(tester);
  });

  testWidgets('right to left puts the check at the top end', (tester) async {
    await pumpGrid(tester, direction: TextDirection.rtl);
    await tapCheck(tester, 0);
    expect(selection.keys, [_key(0)]);
    expect(
      tester.getTopRight(cell(0)).dx,
      greaterThan(tester.getTopRight(cell(1)).dx),
      reason: 'the first cell is on the right',
    );
  });

  group('marks', () {
    Finder mark(int index, String name) => find.descendant(
      of: cell(index),
      matching: find.byKey(ValueKey('mpx-mark-$name')),
    );

    testWidgets(r'$Android: a video shows a play mark and its duration in a '
        'rounded badge at the bottom start', (tester) async {
      await pumpGrid(tester);
      final badge = mark(3, 'badge');
      final rect = tester.getRect(badge);
      final cellRect = tester.getRect(cell(3));
      expect(rect.height, 17);
      expect(rect.left - cellRect.left, 4);
      expect(cellRect.bottom - rect.bottom, 4);
      expect(mark(3, 'play'), findsOneWidget);
      final text = tester.widget<Text>(
        find.descendant(of: badge, matching: find.text('0:08')),
      );
      expect(text.style!.fontSize, 12);
      expect(text.style!.fontWeight, FontWeight.w500);
      expect(
        tester.getTopLeft(find.text('0:08')).dx - rect.left,
        18,
        reason: 'the words 13 after the padding of 5',
      );
      expectThemedText(tester);
    });

    Future<void> withSubtype(LibraryAssetSubtype subtype) async {
      library.insert([
        LibraryAsset(
          id: const LibraryAssetId('marked'),
          kind: LibraryAssetKind.photo,
          subtypes: {subtype},
        ),
      ]);
    }

    Finder marked(String name) => find.descendant(
      of: find.byKey(
        ValueKey<MediaKey>(LibraryKeys.keyOf(const LibraryAssetId('marked'))),
      ),
      matching: find.byKey(ValueKey('mpx-mark-$name')),
    );

    testWidgets('an animated picture shows as a photo', (tester) async {
      await withSubtype(LibraryAssetSubtype.animated);
      for (final policy in [
        LibraryGridPolicy.$Android,
        LibraryGridPolicy.$IOS,
      ]) {
        await pumpGrid(tester, policy: policy);
        for (final name in ['badge', 'live', 'favourite', 'video']) {
          expect(marked(name), findsNothing);
        }
      }
    });

    testWidgets(r'$IOS: a video has an icon at the top start and its duration '
        'bare at the bottom end', (tester) async {
      await pumpGrid(tester, policy: LibraryGridPolicy.$IOS);
      final cellRect = tester.getRect(cell(3));
      expect(
        tester.getRect(mark(3, 'video')).shift(-cellRect.topLeft),
        const Rect.fromLTWH(0, 1, 19, 19),
      );
      expect(mark(3, 'badge'), findsNothing);
      final words = find.descendant(of: cell(3), matching: find.text('0:08'));
      final rect = tester.getRect(words);
      expect(cellRect.right - rect.right, 6);
      expect(cellRect.bottom - rect.bottom, 6);
      final style = tester.widget<Text>(words).style!;
      expect((style.fontSize, style.fontWeight), (11, FontWeight.w600));
      expect(style.shadows, hasLength(1));
      expectThemedText(tester);
    });

    testWidgets(r'$IOS: a live photo', (tester) async {
      await withSubtype(LibraryAssetSubtype.live);
      await pumpGrid(tester, policy: LibraryGridPolicy.$IOS);
      expect(marked('live'), findsOneWidget);
    });

    testWidgets(r'$IOS: a favourite', (tester) async {
      await withSubtype(LibraryAssetSubtype.favourite);
      await pumpGrid(tester, policy: LibraryGridPolicy.$IOS);
      expect(marked('favourite'), findsOneWidget);
    });

    testWidgets(r'$Android: a live photo shows its mark at the top start', (
      tester,
    ) async {
      await withSubtype(LibraryAssetSubtype.live);
      await pumpGrid(tester);
      final live = tester.getRect(marked('live'));
      final cellRect = tester.getRect(
        find.byKey(
          ValueKey<MediaKey>(LibraryKeys.keyOf(const LibraryAssetId('marked'))),
        ),
      );
      expect(live.topLeft - cellRect.topLeft, const Offset(8, 8));
      expect(live.size, const Size(22, 18));
    });

    for (final (name, policy) in const [
      (r'$Android', LibraryGridPolicy.$Android),
      (r'$IOS', LibraryGridPolicy.$IOS),
    ]) {
      testWidgets('$name: an edited item has a pencil before its new length, '
          'or alone', (tester) async {
        Future<void> pump(LibraryAssetKind kind, {Duration? duration}) =>
            tester.pumpWidget(
              Directionality(
                textDirection: TextDirection.ltr,
                child: Center(
                  child: SizedBox.square(
                    dimension: 100,
                    child: LibraryAssetMarks(
                      asset: LibraryAsset(
                        id: const LibraryAssetId('marked'),
                        kind: kind,
                        duration: switch (kind) {
                          LibraryAssetKind.video => const Duration(seconds: 8),
                          _ => null,
                        },
                      ),
                      policy: policy,
                      tokens: const LibraryGridTokens(),
                      labels: _labels,
                      edited: true,
                      duration: duration,
                    ),
                  ),
                ),
              ),
            );
        final pencil = find.byKey(const ValueKey('mpx-mark-edited'));

        await pump(
          LibraryAssetKind.video,
          duration: const Duration(seconds: 5),
        );
        expect(find.text('0:08'), findsNothing);
        expect(
          tester.getRect(pencil).right,
          lessThan(tester.getRect(find.text('0:05')).left),
        );

        await pump(LibraryAssetKind.photo);
        expect(pencil, findsOneWidget);
        expect(find.byType(Text), findsNothing);
      });
    }

    testWidgets('a checked photo sent in high quality says HD', (tester) async {
      await pumpGrid(tester, highQuality: true);
      expect(mark(0, 'badge'), findsNothing);
      await tapCheck(tester, 0);
      expect(
        find.descendant(of: mark(0, 'badge'), matching: find.text('HD')),
        findsOneWidget,
      );
      expect(mark(3, 'play'), findsOneWidget, reason: 'a video keeps its own');
      expectThemedText(tester);
    });
  });

  testWidgets('with diagnostics on, each cell tells how its thumbnail went', (
    tester,
  ) async {
    final lines = <String>[];
    LibraryGridDiagnostics.enabled = true;
    LibraryGridDiagnostics.log = lines.add;
    addTearDown(() {
      LibraryGridDiagnostics.enabled = false;
      LibraryGridDiagnostics.log = debugPrint;
    });
    await pumpGrid(tester);
    // The fake producer never delivers: every cell leaves still waiting.
    await tester.pumpWidget(const SizedBox());
    expect(lines, isNotEmpty);
    expect(lines, everyElement(matches(r'^LABthumb gone (photo|video) \d+$')));
    expect(lines.where((l) => l.contains(' video ')), isNotEmpty);
  });

  testWidgets('cells say kind, duration and selection', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpGrid(tester);
    await tapCheck(tester, 3);
    // Asset 3 is a video of 8 s.
    expect(find.bySemanticsLabel('Video, 0:08'), findsOneWidget);
    final check = tester.getSemantics(
      find.descendant(of: cell(3), matching: find.bySemanticsLabel('Select')),
    );
    expect(check.flagsCollection.isChecked, CheckedState.isTrue);
    expect(check.value, '1');
    handle.dispose();
  });

  group('lookup', () {
    const policy = LibraryGridPolicy.$Android;
    const size = Size(390, 800);
    final columns = policy.columnsFor(size);
    final stride = policy.cellExtent(size.width, columns) + policy.gap;

    testWidgets('answers the first asset of the row at a scroll offset', (
      tester,
    ) async {
      final controller = ScrollController();
      final lookup = LibraryGridLookup();
      addTearDown(controller.dispose);
      addTearDown(lookup.dispose);
      expect(lookup.assetAt(0), isNull);
      expect(lookup.count, 0);
      await pumpGrid(tester, controller: controller, lookup: lookup);
      expect(lookup.count, 10000);
      expect(lookup.assetAt(0)?.id, FakeMediaLibrary.assetAt(0).id);
      final row = policy.padding + 3 * stride + 1;
      expect(lookup.assetAt(row)?.id, FakeMediaLibrary.assetAt(3 * columns).id);
    });

    testWidgets('counts the camera slot in the first two rows', (tester) async {
      final lookup = LibraryGridLookup();
      addTearDown(lookup.dispose);
      await pumpGrid(
        tester,
        lookup: lookup,
        camera: (context, value) => const SizedBox.expand(),
      );
      final second = policy.padding + stride + 1;
      final third = policy.padding + 2 * stride + 1;
      expect(
        lookup.assetAt(second)?.id,
        FakeMediaLibrary.assetAt(columns - 1).id,
      );
      expect(
        lookup.assetAt(third)?.id,
        FakeMediaLibrary.assetAt(2 * (columns - 1)).id,
      );
    });

    testWidgets('stands in the nearest asset held while a far page loads, '
        'and tells when the answer may change', (tester) async {
      final controller = ScrollController();
      final lookup = LibraryGridLookup();
      addTearDown(controller.dispose);
      addTearDown(lookup.dispose);
      var told = 0;
      lookup.addListener(() => told++);
      await pumpGrid(tester, controller: controller, lookup: lookup);
      final far = policy.padding + 2000 * stride;
      final asked = lookup.assetAt(far);
      expect(asked, isNotNull);
      expect(asked!.id, isNot(FakeMediaLibrary.assetAt(2000 * columns).id));
      final before = told;
      controller.jumpTo(far);
      await tester.pump();
      await tester.pump();
      expect(told, greaterThan(before));
      expect(
        lookup.assetAt(far)?.id,
        FakeMediaLibrary.assetAt(2000 * columns).id,
      );
    });

    testWidgets('detaches when the grid goes', (tester) async {
      final lookup = LibraryGridLookup();
      addTearDown(lookup.dispose);
      await pumpGrid(tester, lookup: lookup);
      expect(lookup.assetAt(0), isNotNull);
      await tester.pumpWidget(const SizedBox());
      expect(lookup.assetAt(0), isNull);
    });
  });
}

// A controller whose position records the user offsets it is given.
class _RecordingController extends ScrollController {
  final List<double> offsets = [];

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _RecordingPosition(
    offsets,
    physics: physics,
    context: context,
    oldPosition: oldPosition,
  );
}

class _RecordingPosition extends ScrollPositionWithSingleContext {
  _RecordingPosition(
    this.offsets, {
    required super.physics,
    required super.context,
    super.oldPosition,
  });

  final List<double> offsets;

  @override
  void applyUserOffset(double delta) {
    offsets.add(delta);
    super.applyUserOffset(delta);
  }
}

// The grid at [height] from the top of the screen, past its bottom when
// taller; the screen's height when null.
class _Tall extends StatelessWidget {
  const _Tall({required this.height, required this.child});

  final double? height;
  final Widget child;

  @override
  Widget build(BuildContext context) => switch (height) {
    null => child,
    final height => OverflowBox(
      alignment: Alignment.topCenter,
      minHeight: height,
      maxHeight: height,
      child: child,
    ),
  };
}
