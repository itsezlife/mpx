import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../skin/skin_finders.dart';

void main() {
  const tools = {
    EditTool.quality,
    EditTool.stickers,
    EditTool.brush,
    EditTool.frame,
    EditTool.turn,
  };

  test('one tool per mode, in the order of the modes; the quality is none', () {
    expect(EditEntryRow.of(tools).tools, [EditTool.frame, EditTool.brush]);
    expect(EditEntryRow.of(const {EditTool.quality}).tools, isEmpty);
  });

  test('the modes of a recipe', () {
    const size = MediaDimensions(40, 30);
    final recipe = EditRecipe(source: const RecipeSource(size));
    expect(EditEntryRow.modesIn(null), isEmpty);
    expect(EditEntryRow.modesIn(recipe), isEmpty);
    expect(
      EditEntryRow.modesIn(
        recipe.withGeometry(
          GeometryPart(center: SourcePoint(20, 15), size: SourceSize(20, 10)),
        ),
      ),
      {EditMode.crop},
    );
  });

  testWidgets('the preset row enters tools and turns the quality', (
    tester,
  ) async {
    final asked = <Object>[];
    Future<void> show({required bool isOpen}) => tester.pumpWidget(
      MaterialApp(
        home: EditorTextCheck.unrooted(
          Builder(
            builder: (context) => EditorTextRoot.wrap(
              context,
              const EditorSkin().buildEntryRow(
                context,
                EditEntryRow.of(
                  tools,
                  photoHd: true,
                  onEnter: isOpen ? asked.add : null,
                  onPhotoHd: isOpen ? asked.add : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await show(isOpen: true);
    EditorTextCheck.expectRooted(tester);
    await tester.tap(findPress('Crop'));
    await tester.tap(find.text('HD'));
    expect(asked, [EditTool.frame, false]);

    await show(isOpen: false);
    await tester.tap(findPress('Crop'));
    await tester.tap(find.text('HD'));
    expect(asked, hasLength(2), reason: 'nothing can be entered');
  });
}
