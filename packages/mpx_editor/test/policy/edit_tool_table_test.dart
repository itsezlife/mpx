import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

void main() {
  const table = EditToolTable.everywhere({
    EditSourceKind.photo: EditToolRow(
      on: {EditTool.frame, EditTool.trim},
      off: {EditTool.wheel},
    ),
    EditSourceKind.video: EditToolRow(on: {EditTool.trim, EditTool.wheel}),
  });

  test('a row offers nothing the engines cannot do', () {
    expect(
      table.accessOn(EditPlatform.iOS, EditSourceKind.photo),
      const EditToolAccess(
        can: {EditTool.frame, EditTool.wheel},
        defaults: {EditTool.frame},
      ),
    );
    expect(
      table.accessOn(
        EditPlatform.iOS,
        EditSourceKind.video,
        landed: EditStage.video,
      ),
      const EditToolAccess(can: {EditTool.trim}, defaults: {EditTool.trim}),
    );
    expect(
      table.accessOn(
        EditPlatform.web,
        EditSourceKind.video,
        landed: EditStage.animated,
      ),
      EditToolAccess.none,
    );
  });

  test('a kind without a row has no tools', () {
    expect(
      table.accessOn(EditPlatform.android, EditSourceKind.animation),
      EditToolAccess.none,
    );
  });

  test('a row waits for its own stage', () {
    const row = EditToolRow(on: {EditTool.trim}, from: EditStage.animated);

    EditToolAccess at(EditStage landed) =>
        row.accessOn(EditPlatform.iOS, EditSourceKind.video, landed: landed);

    expect(at(EditStage.videoColour), EditToolAccess.none);
    expect(at(EditStage.animated).defaults, {EditTool.trim});
  });

  test('a host turns tools on and off inside what works', () {
    const access = EditToolAccess(
      can: {EditTool.frame, EditTool.wheel, EditTool.text},
      defaults: {EditTool.frame, EditTool.text},
    );

    expect(access.withHost(), {EditTool.frame, EditTool.text});
    expect(access.withHost(turnedOn: {EditTool.wheel, EditTool.trim}), {
      EditTool.frame,
      EditTool.wheel,
      EditTool.text,
    });
    expect(access.withHost(turnedOff: {EditTool.text}), {EditTool.frame});
    expect(
      access.withHost(
        turnedOn: {EditTool.wheel},
        turnedOff: {EditTool.wheel, EditTool.text},
      ),
      {EditTool.frame},
    );
  });

  test('stickers move only where a video can be made', () {
    expect(
      {
        for (final platform in EditPlatform.values)
          platform: EditReach.movingStickers(platform),
      },
      {
        EditPlatform.android: EditStage.animated,
        EditPlatform.iOS: EditStage.animated,
        EditPlatform.macOS: EditStage.animated,
        EditPlatform.desktop: null,
        EditPlatform.web: null,
      },
    );
  });
}
