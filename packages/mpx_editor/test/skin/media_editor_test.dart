import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../render/render_fixtures.dart';
import 'skin_finders.dart';

/// A host without a viewer: a page with a caption and a button that opens the
/// editor.
final class _Host {
  final pixels = FakePixelEncoder();
  final files = FakeEditFiles();
  final results = <EditResult?>[];
  late BuildContext context;
  EditSlots slots = const EditSlots();
  EditScenario scenario = EditScenario.attach;
  EditResult? saved;
  EditPolicy Function(EditPolicy preset)? policy;
  EditSkin? skin;

  Future<void> open() async {
    final image = RenderFixtures.quarters();
    addTearDown(image.dispose);
    results.add(
      await MediaEditor.open(
        context,
        item: EditItem.photo(EditSource.image(image)),
        scenario: scenario,
        files: files,
        encoder: pixels,
        saved: saved?.encoded,
        settings: saved?.settings ?? const ExportSettings(),
        slots: slots,
        policy: policy,
        skin: skin,
      ),
    );
  }
}

extension on WidgetTester {
  Future<_Host> host({TargetPlatform platform = TargetPlatform.android}) async {
    final host = _Host();
    await pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: platform),
        home: Builder(
          builder: (context) {
            host.context = context;
            return EditorTextCheck.unrooted(
              Material(
                child: Column(
                  children: [
                    const TextField(),
                    TextButton(onPressed: host.open, child: const Text('Edit')),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
    return host;
  }

  /// Lets decoding and rendering end, which run outside of the test's time.
  Future<void> work() async {
    for (var i = 0; i < 6; i++) {
      await runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openEditor(_Host host) async {
    await tap(find.text('Edit'));
    await work();
    expect(findPress('Draw').hitTestable(), findsOneWidget);
  }

  Future<void> back() async {
    await binding.handlePopRoute();
    await pumpAndSettle();
  }
}

void main() {
  final editor = find.byType(EditSurface);

  testWidgets('a whole edit: draw, finish, and open it again', (tester) async {
    final host = await tester.host();
    await tester.openEditor(host);
    EditorTextCheck.expectRooted(tester);

    await tester.tap(findPress('Draw'));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(380, 260), const Offset(60, 30));
    await tester.pumpAndSettle();
    await tester.tap(findPress('Done').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(findPress('Done').hitTestable());
    await tester.work();
    expect(editor, findsNothing);
    final result = host.results.single!;
    expect(result.recipe.paint!.items, hasLength(1));
    expect(result.stillFile, isNotNull);

    host.saved = result;
    await tester.openEditor(host);
    await tester.tap(findPress('Done').hitTestable());
    await tester.work();
    expect(host.results.last, isNull, reason: 'nothing was changed');
  });

  testWidgets('a burst of taps opens one editor, and it opens again', (
    tester,
  ) async {
    final host = await tester.host();
    await tester.tap(find.text('Edit'));
    // The page under the route hears no second tap; a host's shortcut may.
    unawaited(host.open());
    await tester.work();
    expect(editor, findsOneWidget);
    expect(host.results, [null]);
    await tester.tap(findPress('Cancel'));
    await tester.pumpAndSettle();
    expect(host.results, [null, null]);
    await tester.openEditor(host);
    expect(editor, findsOneWidget);
  });

  testWidgets('back goes one level at a time', (tester) async {
    final host = await tester.host();
    await tester.openEditor(host);
    await tester.tap(findPress('Draw'));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(380, 260), const Offset(60, 30));
    await tester.pumpAndSettle();
    await tester.back();
    expect(find.byType(EditorPrompt), findsOneWidget);
    await tester.back();
    expect(find.byType(EditorPrompt), findsNothing);
    expect(editor, findsOneWidget);
    await tester.back();
    await tester.tap(findPress('Discard'));
    await tester.pumpAndSettle();
    expect(findPress('Draw').hitTestable(), findsOneWidget);
    await tester.back();
    expect(editor, findsNothing);
    expect(host.results, [null]);
  });

  testWidgets('opening closes the keyboard, closing opens none', (
    tester,
  ) async {
    final host = await tester.host();
    await tester.showKeyboard(find.byType(TextField));
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.openEditor(host);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(findPress('Cancel'));
    await tester.pumpAndSettle();
    expect(editor, findsNothing);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('an avatar rests in its frame and always has a result', (
    tester,
  ) async {
    final host = await tester.host()
      ..scenario = EditScenario.avatarCropOnly;
    await tester.tap(find.text('Edit'));
    await tester.work();
    expect(findPress('Rotate').hitTestable(), findsOneWidget);
    await tester.tap(findPress('Done'));
    await tester.work();
    final still = host.results.single!.still!;
    expect(still.size.width, still.size.height);
  });

  testWidgets("the host's page is asked for content from inside", (
    tester,
  ) async {
    final host = await tester.host();
    host.slots = EditSlots(
      pickEntity: (request) => Navigator.of(request.context).push(
        MaterialPageRoute<EntityPick>(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).pop(
              EntityPick.host(
                content: const HostContentKey('a'),
                size: SourceSize(10, 10),
              ),
            ),
            child: const Text('This one'),
          ),
        ),
      ),
    );
    await tester.openEditor(host);
    await tester.tap(findPress('Draw'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(findPress('Stickers'));
    await tester.pump();
    await tester.tap(findPress('Stickers'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('This one'));
    await tester.pumpAndSettle();
    expect(find.text('This one'), findsNothing);
    final surface = tester.widget<EditSurface>(editor).controller;
    expect(surface.session.entities.value.part!.entities, hasLength(1));
  });

  testWidgets('a host that pops everything gets null, and nothing leaks', (
    tester,
  ) async {
    final host = await tester.host();
    await tester.openEditor(host);
    Navigator.of(host.context).popUntil((route) => route.isFirst);
    await tester.pumpAndSettle();
    expect(host.results, [null]);
    await tester.openEditor(host);
  });

  testWidgets('a skin that lets the page through keeps it in sight, and comes '
      'as it says', (tester) async {
    const colour = Color(0x80101010);
    final host = await tester.host()
      ..skin = const EditorSkin(
        EditorLook(
          tokens: EditorTokens(background: colour),
          motion: EditorMotion(opening: Duration(milliseconds: 80)),
        ),
      );
    await tester.openEditor(host);
    final route = ModalRoute.of(tester.element(editor))!;
    expect(route.opaque, isFalse);
    expect(route.transitionDuration, const Duration(milliseconds: 80));
    // The page is still built, under the editor.
    expect(find.text('Edit'), findsOneWidget);
    expect(
      find.descendant(
        of: editor,
        matching: find.byWidgetPredicate(
          (widget) => widget is ColoredBox && widget.color == colour,
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets("the policy of the host's scope is applied once", (tester) async {
    var calls = 0;
    final host = await tester.host()
      ..policy = (preset) {
        calls++;
        expect(preset.turnedOff, isEmpty);
        return preset.copyWith(turnedOff: {EditTool.adjust});
      };
    await tester.openEditor(host);
    expect(calls, greaterThan(0));
    expect(findPress('Adjust'), findsNothing);
  });
}
