import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../session/session_driver.dart';
import 'surface_driver.dart';

void main() {
  final sticker = EntityPick.host(
    content: const HostContentKey('sticker'),
    size: SourceSize(40, 40),
  );
  late List<EditPasteRequest> asked;
  late Completer<EntityPick?> answer;

  setUp(() {
    asked = [];
    answer = Completer();
  });

  Future<SurfaceDriver> open({
    Set<EditTool> tools = SessionDriver.photoTools,
    bool hasPaste = true,
    // One that rests with no tool.
    EditPlatform platform = EditPlatform.android,
  }) => SurfaceDriver.open(
    brief: EditBrief(tools: tools),
    platform: platform,
    slots: EditSlots(
      paste: hasPaste
          ? (request) {
              asked.add(request);
              return answer.future;
            }
          : null,
    ),
  );
  List<EditEntity> entitiesOf(SurfaceDriver driver) =>
      driver.session.session.entities.value.part?.entities ?? const [];

  test('from outside of the tools the user draws once it is there', () async {
    final driver = await open();
    expect(driver.surface.paste(), isTrue);
    expect(driver.surface.value.tool, isNull);
    answer.complete(sticker);
    await pumpEventQueue();
    driver.settle();
    expect(driver.surface.value.mode, EditMode.draw);
    expect(entitiesOf(driver), hasLength(1));
    expect(
      driver.session.session.entities.value.selected,
      entitiesOf(driver).single.id,
    );
  });

  test('and from the crop a window rests in', () async {
    final driver = await open(platform: EditPlatform.desktop);
    expect(driver.surface.value.tool, EditTool.frame);
    expect(driver.surface.paste(), isTrue);
    answer.complete(sticker);
    await pumpEventQueue();
    driver.settle();
    expect(driver.surface.value.mode, EditMode.draw);
    expect(entitiesOf(driver), hasLength(1));
  });

  test('while the user draws it is one step', () async {
    final driver = await open()
      ..goInto(EditTool.brush);
    driver.surface.paste();
    answer.complete(sticker);
    await pumpEventQueue();
    expect(entitiesOf(driver), hasLength(1));
    driver.surface.undo();
    expect(entitiesOf(driver), isEmpty);
  });

  test('a burst of keys asks once, and the next time again', () async {
    final driver = await open()
      ..goInto(EditTool.brush);
    expect(
      [for (var i = 0; i < 4; i++) driver.surface.paste()],
      [true, false, false, false],
    );
    answer.complete(null);
    await pumpEventQueue();
    expect(asked, hasLength(1));
    // There was nothing to paste, and nothing has changed.
    expect(entitiesOf(driver), isEmpty);
    expect(driver.surface.value.tool, EditTool.brush);
    expect(driver.surface.paste(), isTrue);
  });

  test('one that fails is reported, and the edit goes on', () async {
    final recorder = RecordingDiagnostics.install();
    final driver = await open();
    driver.surface.paste();
    answer.completeError(StateError('no clipboard'));
    await pumpEventQueue();
    expect(
      recorder.events.single,
      isMpxEvent(
        op: EditOp.hostFailed,
        fields: {'what': 'paste'},
        error: isStateError,
      ),
    );
    expect(driver.surface.value.tool, isNull);
    expect(driver.surface.paste(), isTrue);
  });

  for (final (name, change) in <(String, void Function(SurfaceDriver))>[
    ('the surface is gone', (driver) => driver.surface.dispose()),
    ('a caption is typed', (driver) => driver.surface.isTyping = true),
    ('the user is in the crop', (driver) => driver.goInto(EditTool.frame)),
  ]) {
    test('an answer that comes when $name is dropped', () async {
      final driver = await open();
      driver.surface.paste();
      change(driver);
      answer.complete(sticker);
      await pumpEventQueue();
      expect(entitiesOf(driver), isEmpty);
    });
  }

  test('nobody is asked where nothing can be pasted', () async {
    expect((await open(hasPaste: false)).surface.paste(), isFalse);
    expect(
      (await open(tools: {EditTool.frame, EditTool.brush})).surface.paste(),
      isFalse,
    );
    final cropping = await open()
      ..goInto(EditTool.frame);
    expect(cropping.surface.paste(), isFalse);
    final typing = await open()
      ..goInto(EditTool.text);
    typing.session.session.entities.addText();
    expect(typing.surface.paste(), isFalse);
    expect(asked, isEmpty);
  });

  test('the colours are open only while the user draws, one level of the way '
      'back', () async {
    final driver = await open();
    final SurfaceDriver(:surface) = driver;
    expect(surface.openColours(), isFalse);
    driver.goInto(EditTool.brush);
    expect(surface.openColours(), isTrue);
    expect(surface.isColoursOpen.value, isTrue);
    expect(surface.back(), isTrue);
    expect(surface.isColoursOpen.value, isFalse);
    expect(surface.value.tool, EditTool.brush);
  });
}
