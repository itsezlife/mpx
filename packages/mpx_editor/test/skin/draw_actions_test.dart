import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../session/session_driver.dart';
import '../shell/surface_driver.dart';

/// What the row of controls shows for each tool and each thing selected.
typedef _Row = ({
  String name,
  EditTool tool,
  void Function(EditSession session)? before,
  EditorDrawSection section,
  bool hasColour,
  bool hasSize,
});

void main() {
  void select(EditSession session, EditEntity entity) => session.entities
    ..restore(EntitiesPart([entity]))
    ..select(entity.id);

  final sticker = EditEntity$Host(
    id: const EntityId('sticker'),
    placement: EntityPlacement(center: SourcePoint(40, 30)),
    content: const HostContentKey('a'),
    hint: HostContentHint.sticker,
    baseSize: SourceSize(20, 20),
    animated: false,
  );
  final text = EditEntity$Text(
    id: const EntityId('text'),
    placement: EntityPlacement(center: SourcePoint(40, 30)),
    text: 'Hi',
    style: EntityTextStyle.plain,
    color: const EditColor(0xFF112233),
    typeface: const TypefaceKey('serif'),
    align: EntityTextAlign.end,
    size: 2 / 9,
    maxWidth: 60,
  );

  group('the row of controls:', () {
    final table = <_Row>[
      for (final brush in PaintBrush.values)
        (
          name: brush.name,
          tool: EditTool.brush,
          before: (session) => session.paint.setBrush(brush),
          section: EditorDrawSection.paint,
          hasColour: brush.usesColor,
          hasSize: true,
        ),
      (
        name: 'a shape under the eraser',
        tool: EditTool.shapes,
        before: (session) => session.paint
          ..setBrush(PaintBrush.eraser)
          ..addShape(PaintShapeKind.star),
        section: EditorDrawSection.paint,
        hasColour: true,
        hasSize: true,
      ),
      (
        name: 'texts, none selected',
        tool: EditTool.text,
        before: null,
        section: EditorDrawSection.text,
        hasColour: true,
        hasSize: true,
      ),
      (
        name: 'texts, a sticker selected',
        tool: EditTool.text,
        before: (session) => select(session, sticker),
        section: EditorDrawSection.stickers,
        hasColour: false,
        hasSize: false,
      ),
      (
        name: 'stickers, none selected',
        tool: EditTool.stickers,
        before: null,
        section: EditorDrawSection.stickers,
        hasColour: false,
        hasSize: false,
      ),
      (
        name: 'stickers, a text selected',
        tool: EditTool.stickers,
        before: (session) => select(session, text),
        section: EditorDrawSection.text,
        hasColour: true,
        hasSize: true,
      ),
    ];
    for (final row in table) {
      test(row.name, () async {
        final driver = await SurfaceDriver.open();
        driver.goInto(row.tool);
        row.before?.call(driver.session.session);
        final actions = EditorDrawActions(driver.surface);
        expect(actions.section, row.section);
        expect(actions.colour != null, row.hasColour);
        expect(actions.size != null, row.hasSize);
        actions
          ..setColour(const EditColor(0xFF010203))
          ..setSize(0.5);
        if (row.hasColour) expect(actions.colour, const EditColor(0xFF010203));
        if (row.hasSize) expect(actions.size, closeTo(0.5, 0.001));
      });
    }
  });

  test('the tabs are those of the tools the item has', () async {
    Future<List<EditorDrawSection>> sections(
      Set<EditTool> tools, {
      bool hasContent = true,
    }) async {
      final driver = await SurfaceDriver.open(
        brief: EditBrief(tools: tools),
        slots: EditSlots(pickEntity: hasContent ? (_) async => null : null),
      );
      return EditorDrawActions(driver.surface).sections;
    }

    expect(await sections(SessionDriver.photoTools), EditorDrawSection.values);
    expect(await sections(SessionDriver.photoTools, hasContent: false), [
      EditorDrawSection.paint,
      EditorDrawSection.text,
    ]);
    expect(await sections({EditTool.shapes}), [EditorDrawSection.paint]);
  });

  test('a text shows its own look, the next one is like it', () async {
    final driver = await SurfaceDriver.open();
    driver.goInto(EditTool.text);
    select(driver.session.session, text);
    final actions = EditorDrawActions(driver.surface);
    expect(actions.text.typeface, const TypefaceKey('serif'));
    expect(actions.size, closeTo(1, 0.001));
    actions
      ..nextAlign()
      ..nextStyle();
    expect(actions.text.align, EntityTextAlign.start);
    expect(actions.text.style, EntityTextStyle.filled);
    expect(driver.session.session.entities.look.align, EntityTextAlign.start);
  });

  test('a size is one step, however many moves it took', () async {
    final driver = await SurfaceDriver.open();
    driver
      ..goInto(EditTool.shapes)
      ..session.addShape();
    final paint = driver.session.session.paint;
    // The shape again, selected.
    paint.addShape(PaintShapeKind.star);
    final before = driver.session.recipe;
    final actions = EditorDrawActions(driver.surface);
    for (var i = 0; i < 5; i++) {
      actions.setSize(0.5 + i / 10, isDone: false);
    }
    actions.setSize(1);
    expect(driver.session.recipe, isNot(before));
    expect(driver.surface.undo(), isTrue);
    expect(driver.session.recipe.paint, before.paint);
  });

  test('bursts: one empty text, one shape in place of the last', () async {
    final driver = await SurfaceDriver.open();
    driver.goInto(EditTool.brush);
    final actions = EditorDrawActions(driver.surface)
      ..addText()
      ..addText()
      ..addText();
    final entities = driver.session.session.entities;
    expect(entities.value.phase, isA<EntitiesPhase$Editing>());
    expect(entities.value.part?.entities ?? const [], hasLength(lessThan(2)));
    actions.surface.back();

    actions
      ..takeShape(PaintShapeKind.star)
      ..takeShape(PaintShapeKind.ellipse);
    expect(actions.shape, PaintShapeKind.ellipse);
    expect(driver.session.items, 1);
    expect(actions.brush, isNull);
    actions.takeBrush(PaintBrush.neon);
    expect(actions.shape, isNull);
    expect(actions.brush, PaintBrush.neon);
  });
}
