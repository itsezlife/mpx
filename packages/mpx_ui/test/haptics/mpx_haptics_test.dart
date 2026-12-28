import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';
import 'package:mpx_ui/testing.dart';

import '../library/library_picker_test.dart'
    show PickerHarness, cell, gridLabels, key;

void main() {
  // Goes through the six places that are felt, in this order.
  Future<void> goThrough(WidgetTester tester, {MpxHapticsHook? hook}) async {
    Future<void> dragHeld(Finder from, Finder to) async {
      final gesture = await tester.startGesture(tester.getCenter(from));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await gesture.moveTo(tester.getCenter(to));
      await tester.pump();
      await gesture.up();
      await PickerHarness.settle(tester);
    }

    // The grid: a swipe over three cells, the third past the cap.
    final h = PickerHarness();
    final selection = OrderedPickerSelection(cap: 2);
    await h.pump(
      tester,
      viewerSlot: true,
      reorder: true,
      picker: selection,
      policy: LibraryGridPolicy.$Android.copyWith(errorHaptic: true),
      haptics: hook,
    );
    await dragHeld(cell(0), cell(2));
    expect(selection.keys, [key(0), key(1)]);

    // The viewer's strip, in a route of its own.
    await tester.tap(cell(0));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.tap(
      find.byKey(const ValueKey('mpx-picker-viewer-counter')),
      warnIfMissed: false,
    );
    await PickerHarness.settle(tester);
    Finder inStrip(int index) =>
        find.byKey(ValueKey(('mpx-picker-viewer-strip', key(index))));
    await dragHeld(inStrip(0), inStrip(1));

    // The preview of the selected items.
    await tester.pumpWidget(const SizedBox());
    final clock = PlaybackClock(ticks: ManualPlaybackTickSource());
    final scope = AssetCacheScope(producer: FakeAssetProducer(), clock: clock);
    addTearDown(() {
      scope.dispose();
      clock.dispose();
    });
    final preview = PickerSelectionPreview(
      selection: selection,
      labels: gridLabels,
      onOpen: (_, _) {},
      onReorder: selection.move,
      assetOf: (key) => FakeMediaLibrary.assetAt(0),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: AssetCacheProvider(
          scope: scope,
          child: unthemedHost(
            hook == null
                ? preview
                : MpxHapticsScope(onMoment: hook, child: preview),
          ),
        ),
      ),
    );
    await tester.pump();
    await dragHeld(cell(0), cell(1));
  }

  List<Object?> systemHaptics(WidgetTester tester) {
    final played = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          played.add(call.arguments);
        }
        return null;
      });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    return played;
  }

  testWidgets('a hook gets every moment, and the system plays none', (
    tester,
  ) async {
    final played = systemHaptics(tester);
    final moments = <MpxHapticMoment>[];
    await goThrough(tester, hook: moments.add);
    expect(moments, const [
      MpxHapticMoment.swipeSelect,
      MpxHapticMoment.refusal,
      MpxHapticMoment.lift,
      MpxHapticMoment.drop,
      MpxHapticMoment.lift,
      MpxHapticMoment.drop,
    ]);
    expect(played, isEmpty);
  });

  testWidgets("without a hook they are the system's haptics", (tester) async {
    final played = systemHaptics(tester);
    await goThrough(tester);
    expect(played, const [
      'HapticFeedbackType.selectionClick',
      'HapticFeedbackType.heavyImpact',
      'HapticFeedbackType.mediumImpact',
      'HapticFeedbackType.selectionClick',
      'HapticFeedbackType.mediumImpact',
      'HapticFeedbackType.selectionClick',
    ]);
  });

  test('no other file of the package plays a haptic itself', () {
    final direct = RegExp(r'HapticFeedback|SystemSound|Feedback\.for');
    expect(
      [
        for (final file in Directory('lib').listSync(recursive: true))
          if (file is File &&
              file.path.endsWith('.dart') &&
              direct.hasMatch(file.readAsStringSync()))
            file.uri.pathSegments.last,
      ],
      ['mpx_haptics.dart'],
    );
  });
}
