import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

const _screen = Size(320, 480);

EditorMenuEntry _item(String label, List<String> log) =>
    EditorMenuEntry.item(label: label, onChosen: () => log.add(label));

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
  test('each platform has its menus', () {
    // Written out, so that a changed default shows here.
    final web = EditorMenuPolicy.$Android.copyWith(
      form: EditorMenuForm.column,
      place: EditorMenuPlace.pointer,
      rowExtent: 48,
      holdsToFill: false,
      check: EditorMenuCheck.end,
      opensBeside: false,
      buttonSide: EditorPopoverSide.above,
      showsAll: false,
    );
    final desktop = EditorMenuPolicy.$Android.copyWith(
      form: EditorMenuForm.column,
      place: EditorMenuPlace.pointer,
      rowExtent: 33,
      holdsToFill: false,
      check: EditorMenuCheck.start,
      opensBeside: true,
      buttonSide: EditorPopoverSide.aboveEnd,
      showsAll: true,
    );
    for (final (platform, input, expected) in [
      (
        EditPlatform.android,
        EditInputClass.touch,
        web.copyWith(
          form: EditorMenuForm.row,
          place: EditorMenuPlace.middle,
          holdsToFill: true,
        ),
      ),
      (
        EditPlatform.iOS,
        EditInputClass.touch,
        web.copyWith(form: EditorMenuForm.row, place: EditorMenuPlace.frame),
      ),
      (EditPlatform.macOS, EditInputClass.pointer, desktop),
      (EditPlatform.desktop, EditInputClass.pointer, desktop),
      (EditPlatform.web, EditInputClass.pointer, web),
      (EditPlatform.web, EditInputClass.touch, web),
    ]) {
      expect(
        EditorMenuPolicy.forEnvironment(
          EditEnvironment(
            platform: platform,
            width: EditWidthClass.narrow,
            input: input,
          ),
        ),
        expected,
        reason: '$platform $input',
      );
    }
  });

  test('a part of the plate grows from its share, for its time', () {
    const growth = EditorPopoverGrowth(from: 0.5, until: 0.6);
    expect([0.0, 0.3, 0.6, 1.0].map(growth.at), [0.5, 0.75, 1, 1]);
    expect(EditorPopoverGrowth.none.at(0), 1);
  });

  testWidgets('from the end of a button it goes up and back', (tester) async {
    const button = Rect.fromLTWH(200, 300, 40, 40);
    for (final (direction, corner) in [
      (TextDirection.ltr, const Offset(240, 292)),
      (TextDirection.rtl, const Offset(200, 292)),
    ]) {
      await tester.showMenu(
        EditorMenu(
          entries: [_item('One', [])],
          anchor: button,
          side: EditorPopoverSide.aboveEnd,
          label: 'Menu',
          back: 'Back',
          onClose: () {},
        ),
        direction: direction,
      );
      expect(switch (direction) {
        TextDirection.ltr => tester.plate.bottomRight,
        TextDirection.rtl => tester.plate.bottomLeft,
      }, corner);
    }
  });

  testWidgets('a line, a text, a line of the host and keys', (tester) async {
    var closed = 0;
    final log = <String>[];
    List<EditorMenuEntry> entries() => [
      const EditorMenuEntry.text('About'),
      const EditorMenuEntry.separator(),
      EditorMenuEntry.item(
        label: 'Go',
        shortcut: 'Ctrl+G',
        onChosen: () => log.add('Go'),
      ),
      EditorMenuEntry.custom(
        (context, close) => EditorPress(
          label: 'Own',
          onPressed: close,
          child: const Text('Own'),
        ),
      ),
    ];
    EditorMenu menu(EditorMenuForm form) => EditorMenu(
      key: ValueKey(form),
      entries: entries(),
      anchor: const Rect.fromLTWH(100, 400, 40, 40),
      form: form,
      label: 'Menu',
      back: 'Back',
      onClose: () => closed++,
    );
    await tester.showMenu(menu(EditorMenuForm.row));
    expect(find.text('Ctrl+G'), findsNothing);

    await tester.showMenu(menu(EditorMenuForm.column));
    expect(find.text('Ctrl+G'), findsOneWidget);
    await tester.tap(find.text('About'), warnIfMissed: false);
    expect(closed, 0);
    await tester.tap(find.text('Own'));
    await tester.tap(find.text('Go'));
    expect(closed, 1);
    expect(log, isEmpty);
  });

  testWidgets('what is on has its mark at the end, or in place of its sign', (
    tester,
  ) async {
    for (final check in EditorMenuCheck.values) {
      await tester.showMenu(
        EditorMenu(
          key: ValueKey(check),
          entries: [
            for (final isOn in [true, false])
              EditorMenuEntry.item(
                label: isOn ? 'On' : 'Off',
                glyph: const EditorGlyph.icon(Icons.star),
                isChecked: isOn,
                onChosen: () {},
              ),
          ],
          anchor: const Rect.fromLTWH(100, 400, 40, 40),
          check: check,
          label: 'Menu',
          back: 'Back',
          onClose: () {},
        ),
      );
      final mark = tester.getCenter(find.byIcon(Icons.check_rounded)).dx;
      final word = tester.getRect(find.text('On'));
      final isAtEnd = check == EditorMenuCheck.end;
      expect(mark, isAtEnd ? greaterThan(word.right) : lessThan(word.left));
      expect(find.byIcon(Icons.star), findsNWidgets(isAtEnd ? 2 : 1));
      expect(tester.getTopLeft(find.text('Off')).dx, word.left);
    }
  });

  testWidgets('what is turned on and off while the menu stays has a mark that '
      'fills, back from where it is, at once without animations', (
    tester,
  ) async {
    Future<void> show({required bool isOn, bool isStill = false}) =>
        tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(disableAnimations: isStill),
                child: Material(
                  child: EditorMenu(
                    entries: [
                      EditorMenuEntry.item(
                        label: 'Filled',
                        isChecked: isOn,
                        keepsOpen: true,
                        onChosen: () {},
                      ),
                    ],
                    anchor: const Rect.fromLTWH(100, 400, 40, 40),
                    check: EditorMenuCheck.start,
                    tokens: EditorPopoverTokens.$Desktop,
                    label: 'Menu',
                    back: 'Back',
                    onClose: () {},
                  ),
                ),
              ),
            ),
          ),
        );
    double full() {
      final check = find.byIcon(Icons.check_rounded);
      if (check.evaluate().isEmpty) return 0;
      return tester
          .widget<Opacity>(
            find.ancestor(of: check, matching: find.byType(Opacity)).first,
          )
          .opacity;
    }

    await show(isOn: false);
    await tester.pumpAndSettle();
    expect(full(), 0);
    await show(isOn: true);
    await tester.pump(const Duration(milliseconds: 80));
    expect(full(), closeTo(0.5, 0.01));
    await show(isOn: false);
    await tester.pump(const Duration(milliseconds: 80));
    expect(full(), closeTo(0.25, 0.01));
    await tester.pumpAndSettle();
    await show(isOn: true, isStill: true);
    await tester.pump();
    expect(full(), 1);
  });

  testWidgets('a line has the colours of the menu under a pointer, and is no '
      'narrower than it says', (tester) async {
    await tester.showMenu(
      EditorMenu(
        entries: [_item('A', [])],
        anchor: const Rect.fromLTWH(100, 400, 40, 40),
        tokens: EditorPopoverTokens.$Desktop,
        label: 'Menu',
        back: 'Back',
        onClose: () {},
      ),
    );
    expect(tester.plate.width, 108);
    expect(
      tester.widget<InkResponse>(find.byType(InkResponse)).hoverColor,
      const Color(0xFF343940),
    );
  });

  testWidgets('a group beside the menu: by a press, by the pointer, turned at '
      'the edge', (tester) async {
    final log = <String>[];
    Future<void> show(double x) => tester.showMenu(
      EditorMenu(
        key: ValueKey(x),
        entries: [
          _item('One', log),
          EditorMenuEntry.group(label: 'More', entries: [_item('Inside', log)]),
        ],
        anchor: Offset(x, 200) & Size.zero,
        side: EditorPopoverSide.corner,
        opensBeside: true,
        label: 'Menu',
        back: 'Back',
        onClose: () => log.add('closed'),
      ),
    );
    await show(10);
    final menu = tester.plate;
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('One'), findsOneWidget);
    final beside = tester.getRect(find.byType(SingleChildScrollView).last);
    expect(beside.left, menu.right);
    expect(
      tester.getCenter(find.text('Inside')).dy,
      tester.getCenter(find.text('More')).dy,
    );
    await tester.tap(find.text('Inside'));
    expect(log, ['closed', 'Inside']);

    await show(312);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text('More')));
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(find.text('Inside')).dx,
      lessThan(tester.getRect(find.text('More')).left),
    );
    // On its own entries it stays, on another line of the menu it goes.
    await mouse.moveTo(tester.getCenter(find.text('Inside')));
    await tester.pumpAndSettle();
    expect(find.text('Inside'), findsOneWidget);
    await mouse.moveTo(tester.getCenter(find.text('One')));
    await tester.pumpAndSettle();
    expect(find.text('Inside'), findsNothing);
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
          EditorMenuEntry.group(
            label: 'More',
            entries: [
              EditorMenuEntry.item(
                label: 'On',
                isChecked: true,
                onChosen: () => log.add('On'),
              ),
              EditorMenuEntry.item(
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
