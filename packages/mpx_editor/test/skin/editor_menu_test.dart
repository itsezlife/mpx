import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

const _screen = Size(320, 480);

EditorMenuEntry _item(String label, List<String> log) =>
    EditorMenuEntry$Item(label: label, onChosen: () => log.add(label));

extension on WidgetTester {
  Future<void> showMenu(
    EditorMenu menu, {
    TextDirection direction = TextDirection.ltr,
    double textScale = 1,
  }) async {
    view
      ..physicalSize = _screen
      ..devicePixelRatio = 1;
    addTearDown(view.reset);
    await pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: _screen,
            textScaler: TextScaler.linear(textScale),
          ),
          child: Directionality(
            textDirection: direction,
            child: Material(child: menu),
          ),
        ),
      ),
    );
    await pumpAndSettle();
  }

  Rect get plate => getRect(find.byType(SingleChildScrollView));
}

void main() {
  test('each platform has its form, its place and its way to fill', () {
    EditorMenuPolicy of(EditPlatform platform, EditInputClass input) =>
        EditorMenuPolicy.forEnvironment(
          EditEnvironment(
            platform: platform,
            width: EditWidthClass.narrow,
            input: input,
          ),
        );
    const row = EditorMenuForm.row;
    const column = EditorMenuForm.column;
    const touch = EditInputClass.touch;
    const pointer = EditInputClass.pointer;
    for (final (platform, input, form, place, extent, holds) in [
      (EditPlatform.android, touch, row, EditorMenuPlace.middle, 48, true),
      (EditPlatform.iOS, touch, row, EditorMenuPlace.frame, 48, false),
      (EditPlatform.macOS, pointer, column, EditorMenuPlace.pointer, 33, false),
      (
        EditPlatform.desktop,
        pointer,
        column,
        EditorMenuPlace.pointer,
        33,
        false,
      ),
      (EditPlatform.web, pointer, column, EditorMenuPlace.pointer, 48, false),
      (EditPlatform.web, touch, column, EditorMenuPlace.pointer, 48, false),
    ]) {
      expect(
        of(platform, input),
        EditorMenuPolicy(
          form: form,
          place: place,
          rowExtent: extent.toDouble(),
          holdsToFill: holds,
        ),
        reason: '$platform $input',
      );
    }
  });

  group('it lies inside of the surface:', () {
    final cases = <(String, Rect, EditorPopoverSide, TextDirection)>[
      for (final direction in TextDirection.values)
        for (final side in EditorPopoverSide.values)
          for (final (name, anchor) in [
            ('middle', const Rect.fromLTWH(150, 240, 20, 20)),
            ('top left', Rect.zero),
            ('bottom right', const Rect.fromLTWH(320, 480, 0, 0)),
            ('everywhere', const Rect.fromLTWH(0, 0, 320, 480)),
          ])
            ('$name, ${side.name}, ${direction.name}', anchor, side, direction),
    ];
    for (final (name, anchor, side, direction) in cases) {
      for (final form in EditorMenuForm.values) {
        for (final scale in [1.0, 2.5]) {
          testWidgets('$name, ${form.name}, text $scale', (tester) async {
            await tester.showMenu(
              EditorMenu(
                entries: [
                  for (final word in ['Delete', 'Edit', 'Flip', 'Duplicate'])
                    _item(word, []),
                ],
                anchor: anchor,
                side: side,
                form: form,
                label: 'Menu',
                back: 'Back',
                padding: const EdgeInsets.only(top: 30, bottom: 60),
                onClose: () {},
              ),
              direction: direction,
              textScale: scale,
            );
            const free = Rect.fromLTRB(8, 38, 312, 412);
            expect(free.intersect(tester.plate), tester.plate);
            expect(tester.takeException(), isNull);
          });
        }
      }
    }
  });

  testWidgets('at the pointer it goes down and forward, and turns at an edge', (
    tester,
  ) async {
    Future<Rect> at(Offset place, TextDirection direction) async {
      await tester.pumpWidget(const SizedBox());
      await tester.showMenu(
        EditorMenu(
          entries: [_item('One', [])],
          anchor: place & Size.zero,
          side: EditorPopoverSide.corner,
          label: 'Menu',
          back: 'Back',
          onClose: () {},
        ),
        direction: direction,
      );
      return tester.plate;
    }

    const middle = Offset(160, 200);
    expect((await at(middle, TextDirection.ltr)).topLeft, middle);
    expect((await at(middle, TextDirection.rtl)).topRight, middle);
    // Too wide for either side: it moves only as far as the edge.
    const wide = Offset(180, 200);
    await tester.pumpWidget(const SizedBox());
    await tester.showMenu(
      EditorMenu(
        entries: [_item('Very long words', [])],
        anchor: wide & Size.zero,
        side: EditorPopoverSide.corner,
        label: 'Menu',
        back: 'Back',
        onClose: () {},
      ),
    );
    expect(tester.plate.right, 312);
    expect(tester.plate.top, 200);
    const corner = Offset(300, 460);
    expect((await at(corner, TextDirection.ltr)).bottomRight, corner);
    const left = Offset(20, 200);
    expect((await at(left, TextDirection.rtl)).topLeft, left);
  });

  testWidgets('the first choice counts, a burst is one', (tester) async {
    final log = <String>[];
    var closed = 0;
    await tester.showMenu(
      EditorMenu(
        entries: [_item('One', log), _item('Two', log)],
        anchor: const Rect.fromLTWH(100, 300, 40, 40),
        label: 'Menu',
        back: 'Back',
        onClose: () => closed++,
      ),
    );
    await tester.tap(find.text('One'));
    await tester.tap(find.text('One'));
    await tester.tap(find.text('Two'));
    await tester.pump();
    expect(log, ['One']);
    expect(closed, 1);
  });

  testWidgets('a group takes the place of the entries, and leads back', (
    tester,
  ) async {
    final log = <String>[];
    await tester.showMenu(
      EditorMenu(
        entries: [
          _item('One', log),
          EditorMenuEntry$Group(
            label: 'More',
            entries: [
              EditorMenuEntry$Item(
                label: 'On',
                isChecked: true,
                onChosen: () => log.add('On'),
              ),
              EditorMenuEntry$Item(
                label: 'Off',
                isChecked: false,
                keepsOpen: true,
                onChosen: () => log.add('Off'),
              ),
            ],
          ),
        ],
        anchor: const Rect.fromLTWH(100, 300, 40, 40),
        label: 'Menu',
        back: 'Back',
        onClose: () {},
      ),
    );
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('One'), findsNothing);
    expect(
      tester.getSemantics(find.bySemanticsLabel('On')),
      isSemantics(isSelected: true, isButton: true),
    );
    await tester.tap(find.text('Off'));
    await tester.tap(find.text('Off'));
    expect(log, ['Off', 'Off']);
    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pumpAndSettle();
    expect(find.text('One'), findsOneWidget);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('On'));
    expect(log.last, 'On');
  });

  testWidgets('its words have the text root, in a page without one', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: EditorTextCheck.unrooted(
          Builder(
            builder: (context) => EditorTextRoot.wrap(
              context,
              EditorMenu(
                entries: [_item('One', [])],
                anchor: const Rect.fromLTWH(100, 300, 40, 40),
                label: 'Menu',
                back: 'Back',
                onClose: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    EditorTextCheck.expectRooted(tester);
  });
}
