import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'surface_driver.dart';

/// What the text was before and what was typed; null for a new one.
enum _Text {
  empty(null, ''),
  typed(null, 'new'),
  changed('was', 'is'),
  emptied('was', '');

  const _Text(this.before, this.after);

  final String? before;
  final String after;
}

Future<(SurfaceDriver, EntitiesController)> _typing(
  _Text text,
  EditTypingPolicy typing,
) async {
  final driver = await SurfaceDriver.open();
  driver.surface.policy = driver.surface.policy.copyWith(typing: typing);
  driver.goInto(EditTool.text);
  final entities = driver.session.session.entities..addText();
  if (text.before case final before?) {
    entities
      ..editText(before)
      ..commitEdit()
      ..startEdit();
  }
  entities.editText(text.after);
  return (driver, entities);
}

void main() {
  const keeps = EditTypingAnswer.keeps;
  const drops = EditTypingAnswer.drops;
  const removes = EditTypingAnswer.removes;

  for (final (platform, clear, done, back) in [
    (EditPlatform.android, removes, keeps, keeps),
    (EditPlatform.iOS, removes, keeps, keeps),
    (EditPlatform.macOS, removes, keeps, drops),
    (EditPlatform.desktop, removes, keeps, drops),
    (EditPlatform.web, removes, keeps, drops),
  ]) {
    test('the answers on ${platform.name}', () {
      final typing = EditPolicy.forEnvironment(
        EditEnvironment(
          platform: platform,
          width: EditWidthClass.narrow,
          input: EditInputClass.touch,
        ),
      ).typing;
      expect(typing.of(EditTypingEvent.clear), clear);
      expect(typing.of(EditTypingEvent.done), done);
      expect(typing.of(EditTypingEvent.back), back);
    });
  }

  for (final (answer, text, says) in [
    (keeps, _Text.empty, null),
    (keeps, _Text.typed, 'new'),
    (keeps, _Text.changed, 'is'),
    (keeps, _Text.emptied, null),
    (drops, _Text.empty, null),
    (drops, _Text.typed, null),
    (drops, _Text.changed, 'was'),
    (drops, _Text.emptied, 'was'),
    (removes, _Text.empty, null),
    (removes, _Text.typed, null),
    (removes, _Text.changed, null),
    (removes, _Text.emptied, null),
  ]) {
    for (final event in EditTypingEvent.values) {
      test('${event.name}, which ${answer.name}: ${text.name}', () async {
        final (driver, entities) = await _typing(
          text,
          EditTypingPolicy({event: answer}),
        );
        final surface = driver.surface;
        expect(surface.endTyping(event), isTrue);
        // The rest of a burst.
        expect(surface.endTyping(event), isFalse);
        expect(entities.value.phase, isA<EntitiesPhase$Idle>());
        expect(
          [
            for (final entity in entities.value.part?.entities ?? const [])
              (entity as EditEntity$Text).text,
          ],
          [?says],
        );
        expect(surface.value.tool, EditTool.text);
        if (answer != drops) expect(entities.value.selected, isNull);
      });
    }
  }

  test('a text that was taken away is back with undo', () async {
    final (driver, entities) = await _typing(
      _Text.changed,
      const EditTypingPolicy({}),
    );
    driver.surface.endTyping(EditTypingEvent.clear);
    expect(entities.value.part, isNull);
    expect(driver.surface.undo(), isTrue);
    expect(
      (entities.value.part!.entities.single as EditEntity$Text).text,
      'was',
    );
  });

  test('back is the event of that name', () async {
    for (final (typing, says) in [
      (EditTypingPolicy.$Phone, 'is'),
      (EditTypingPolicy.$Desktop, 'was'),
    ]) {
      final (driver, entities) = await _typing(_Text.changed, typing);
      expect(driver.surface.back(), isTrue);
      expect(
        (entities.value.part!.entities.single as EditEntity$Text).text,
        says,
      );
    }
  });

  test('nothing is typed: there is nothing to end', () async {
    final driver = await SurfaceDriver.open();
    for (final event in EditTypingEvent.values) {
      expect(driver.surface.endTyping(event), isFalse);
    }
  });
}
