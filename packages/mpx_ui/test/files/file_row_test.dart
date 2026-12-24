import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';
import 'package:mpx_ui/testing.dart';

const _style = FileRowStyle.$Android;
const _thumbnail = MediaKey$External('thumbnail');

void main() {
  late FakeAssetProducer producer;
  late AssetCacheScope scope;
  late int taps;
  late int longPresses;

  setUp(() {
    taps = 0;
    longPresses = 0;
  });

  Future<void> pump(
    WidgetTester tester,
    Widget row, {
    TextDirection direction = TextDirection.ltr,
  }) async {
    producer = FakeAssetProducer();
    final clock = PlaybackClock(ticks: ManualPlaybackTickSource());
    scope = AssetCacheScope(producer: producer, clock: clock);
    addTearDown(() {
      scope.dispose();
      clock.dispose();
    });
    await tester.pumpWidget(
      unthemedHost(
        Directionality(
          textDirection: direction,
          child: AssetCacheProvider(
            scope: scope,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: 400, child: row),
            ),
          ),
        ),
      ),
    );
  }

  FileRow row({
    String name = 'report.pdf',
    MediaKey? thumbnail,
    String? subtitle = '1.5 MB',
    bool selected = false,
    bool enabled = true,
    Widget? trailing,
    bool tappable = true,
    FilePressBuilder? press,
  }) => FileRow(
    name: name,
    subtitle: subtitle,
    thumbnail: thumbnail,
    selected: selected,
    enabled: enabled,
    trailing: trailing,
    style: _style,
    press: press,
    onTap: tappable ? () => taps++ : null,
    onLongPress: tappable ? () => longPresses++ : null,
  );

  Rect rectOf(WidgetTester tester, Finder finder) => tester.getRect(finder);

  final badge = find.byType(FileBadge);
  final check = find.byKey(const ValueKey('mpx-file-check'));
  final tile = find.byKey(const ValueKey('mpx-file-tile'));
  final press = find.byKey(const ValueKey('mpx-file-press'));

  double pressOf(WidgetTester tester) =>
      tester.widget<FadeTransition>(press).opacity.value;

  testWidgets('the badge, the name and the subtitle stand where the style '
      'puts them', (tester) async {
    await pump(tester, row());
    expect(rectOf(tester, find.byType(FileRow)).height, 64);
    expect(rectOf(tester, badge), const Rect.fromLTWH(15, 12, 42, 42));
    expect(find.text('pdf'), findsOneWidget);
    expect(tester.getTopLeft(find.text('report.pdf')), const Offset(72, 9));
    expect(tester.getTopLeft(find.text('1.5 MB')), const Offset(72, 34));
    expectThemedText(tester);
  });

  testWidgets('every preset keeps its height at the usual text scale', (
    tester,
  ) async {
    for (final style in [FileRowStyle.$Android, FileRowStyle.$IOS]) {
      await pump(
        tester,
        FileRow(name: 'report.pdf', subtitle: '1.5 MB', style: style),
      );
      expect(rectOf(tester, find.byType(FileRow)).height, style.height);
    }
  });

  testWidgets('right to left mirrors it', (tester) async {
    await pump(
      tester,
      row(selected: true, trailing: const SizedBox.square(dimension: 20)),
      direction: TextDirection.rtl,
    );
    expect(rectOf(tester, badge), const Rect.fromLTWH(343, 12, 42, 42));
    expect(tester.getTopRight(find.text('report.pdf')).dx, 400 - 72);
    // The check goes to the badge's other bottom corner.
    expect(rectOf(tester, check), const Rect.fromLTWH(338, 36, 24, 24));
  });

  testWidgets('a long name is cut in the middle, on one line', (tester) async {
    await pump(tester, row(name: '${'long ' * 30}name.pdf'));
    final shown = tester
        .widget<RichText>(
          find.descendant(
            of: find.byType(MiddleElidedText),
            matching: find.byType(RichText),
          ),
        )
        .text
        .toPlainText();
    expect(shown, startsWith('long'));
    expect(shown, contains('…'));
    expect(shown, endsWith('.pdf'));
    expect(rectOf(tester, find.byType(FileRow)).height, 64);
  });

  testWidgets('a row without a subtitle centres its name', (tester) async {
    await pump(tester, row(subtitle: null));
    expect(tester.getCenter(find.text('report.pdf')).dy, 32);
  });

  testWidgets('a larger text scale grows the row instead of overlapping', (
    tester,
  ) async {
    await pump(
      tester,
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(3)),
        child: row(),
      ),
    );
    expect(rectOf(tester, find.byType(FileRow)).height, greaterThan(64));
    expect(
      rectOf(tester, find.text('1.5 MB')).top,
      greaterThanOrEqualTo(
        rectOf(tester, find.byType(MiddleElidedText)).bottom,
      ),
    );
  });

  testWidgets('the thumbnail takes the tile\'s place once it is there', (
    tester,
  ) async {
    await pump(tester, row(thumbnail: _thumbnail));
    double tileOpacity() => tester
        .widget<FadeTransition>(
          find.ancestor(of: tile, matching: find.byType(FadeTransition)).first,
        )
        .opacity
        .value;
    expect(find.byType(AssetView), findsOneWidget);
    expect(tileOpacity(), 1);
    producer.last.advance(AssetStage.full);
    await tester.pumpAndSettle();
    expect(tileOpacity(), 0);
  });

  testWidgets('a file without a thumbnail asks the cache for nothing', (
    tester,
  ) async {
    await pump(tester, row());
    expect(find.byType(AssetView), findsNothing);
    expect(producer.attempts, isEmpty);
  });

  testWidgets('the check shows over the badge\'s corner while selected', (
    tester,
  ) async {
    await pump(tester, row());
    expect(check, findsNothing);
    await pump(tester, row(selected: true));
    await tester.pumpAndSettle();
    expect(rectOf(tester, check), const Rect.fromLTWH(38, 36, 24, 24));
    await pump(tester, row());
    await tester.pumpAndSettle();
    expect(check, findsNothing);
  });

  testWidgets('a disabled row is dimmed and still reports its taps, so its '
      'owner can say why', (tester) async {
    await pump(tester, row(enabled: false));
    final opacity = tester.widget<Opacity>(find.byType(Opacity));
    expect(opacity.opacity, _style.disabledOpacity);
    await tester.tap(find.byType(FileRow));
    expect(taps, 1);
  });

  testWidgets('a press lights the row and fades after it', (tester) async {
    await pump(tester, row());
    expect(pressOf(tester), 0);
    final gesture = await tester.startGesture(const Offset(200, 30));
    await tester.pump(kPressTimeout);
    expect(pressOf(tester), 1);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(pressOf(tester), 0);
    expect(taps, 1);
  });

  testWidgets('a quick tap lights it too', (tester) async {
    await pump(tester, row());
    await tester.tap(find.byType(FileRow));
    await tester.pump();
    expect(pressOf(tester), 1);
    await tester.pumpAndSettle();
    expect(pressOf(tester), 0);
  });

  testWidgets('a burst of taps reports each once and leaves no press on', (
    tester,
  ) async {
    await pump(tester, row());
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.byType(FileRow));
    }
    await tester.pumpAndSettle();
    expect(taps, 5);
    expect(longPresses, 0);
    expect(pressOf(tester), 0);
  });

  testWidgets('a long press is not a tap', (tester) async {
    await pump(tester, row());
    await tester.longPress(find.byType(FileRow));
    await tester.pumpAndSettle();
    expect((taps, longPresses), (0, 1));
    expect(pressOf(tester), 0);
  });

  testWidgets('a host\'s press builder takes the place of the highlight', (
    tester,
  ) async {
    late FilePress given;
    await pump(
      tester,
      row(
        press: (context, press) {
          given = press;
          return GestureDetector(
            key: const ValueKey('ink'),
            behavior: HitTestBehavior.opaque,
            onTap: press.onTap,
            onLongPress: press.onLongPress,
            child: press.child,
          );
        },
      ),
    );
    expect(press, findsNothing);
    expect(
      rectOf(tester, find.byKey(const ValueKey('ink'))),
      const Rect.fromLTWH(0, 0, 400, 64),
    );
    expect(given.radius, BorderRadius.zero);
    await tester.tap(find.byType(FileRow));
    await tester.longPress(find.byType(FileRow));
    expect((taps, longPresses), (1, 1));
  });

  testWidgets('a host\'s press builder leaves the row one button', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      row(
        press: (context, press) =>
            GestureDetector(onTap: press.onTap, child: press.child),
      ),
    );
    expect(
      tester.getSemantics(find.byType(FileRow)),
      matchesSemantics(
        label: 'report.pdf, 1.5 MB',
        isButton: true,
        hasSelectedState: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
        hasLongPressAction: true,
        children: [],
      ),
    );
    semantics.dispose();
  });

  testWidgets('a row nobody can press asks for no press feedback', (
    tester,
  ) async {
    await pump(
      tester,
      row(tappable: false, press: (_, _) => fail('nothing to press')),
    );
    expect(find.text('report.pdf'), findsOneWidget);
  });

  testWidgets('the trailing slot takes its own taps', (tester) async {
    var removed = 0;
    await pump(
      tester,
      row(
        trailing: GestureDetector(
          onTap: () => removed++,
          child: const SizedBox.square(
            key: ValueKey('remove'),
            dimension: 40,
            child: ColoredBox(color: Color(0xFF00FF00)),
          ),
        ),
      ),
    );
    expect(
      rectOf(tester, find.byKey(const ValueKey('remove'))),
      const Rect.fromLTWH(352, 12, 40, 40),
    );
    await tester.tap(find.byKey(const ValueKey('remove')));
    expect((removed, taps), (1, 0));
  });

  testWidgets('reads as one button: the whole name, the size, selected', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final name = '${'long ' * 30}name.pdf';
    await pump(tester, row(name: name, selected: true));
    expect(
      tester.getSemantics(find.byType(FileRow)),
      matchesSemantics(
        label: '$name, 1.5 MB',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
        hasLongPressAction: true,
      ),
    );
    await pump(tester, row(enabled: false));
    expect(
      tester.getSemantics(find.byType(FileRow)),
      matchesSemantics(
        label: 'report.pdf, 1.5 MB',
        isButton: true,
        hasSelectedState: true,
        hasEnabledState: true,
        hasTapAction: true,
        hasLongPressAction: true,
      ),
    );
    // Nothing to press or select: a plain description.
    await pump(tester, row(tappable: false));
    expect(
      tester.getSemantics(find.byType(FileRow)),
      matchesSemantics(label: 'report.pdf, 1.5 MB'),
    );
    semantics.dispose();
  });
}
