import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import 'entities_driver.dart';

const _at = Offset(100, 120);
const _android = EntitiesPolicy.$Android;

final _pick = EntityPick.host(
  content: const HostContentKey('host/1'),
  size: SourceSize(512, 512),
);

void main() {
  final sticker = EntitiesDriver.sticker();
  final text = EntitiesDriver.text();

  group('adding', () {
    test('host content stands in the middle, selected: one step', () {
      final driver = EntitiesDriver(_android);
      final id = driver.tool.add(
        EntityPick.host(
          content: const HostContentKey('host/1'),
          size: SourceSize(100, 200),
          animated: true,
        ),
      );
      final entity = driver.entities.single as EditEntity$Host;
      expect(entity.placement.center, SourcePoint(2000, 1500));
      expect(entity.placement.scale, 0.75);
      expect(entity.baseSize, SourceSize(1000, 2000));
      expect(entity.animated, isTrue);
      expect(driver.state.selected, id);
      expect(driver.steps, [driver.state.part]);
    });

    test('a photo keeps its file and its shape', () {
      final driver = EntitiesDriver(_android, isShown: false);
      driver.tool.add(
        EntityPick.photo(
          asset: RecipeAssetId('a.jpg'),
          size: SourceSize(1920, 1080),
        ),
      );
      final entity = driver.entities.single as EditEntity$Photo;
      expect(entity.asset, RecipeAssetId('a.jpg'));
      expect(entity.baseSize, SourceSize(2000, 1125));
      expect(entity.placement.center, SourcePoint(2000, 1500));
    });

    test('the next one stands beside the one in its place', () {
      final driver = EntitiesDriver(_android)
        ..tool.add(_pick)
        ..tool.add(_pick);
      expect(
        [for (final entity in driver.entities) entity.placement.center],
        [SourcePoint(2000, 1500), SourcePoint(2400, 1900)],
      );
      for (var i = 0; i < 30; i++) {
        driver.tool.add(_pick);
      }
      expect({for (final entity in driver.entities) entity.id}, hasLength(32));
    });

    test('a second request while one is open is dropped', () async {
      final driver = EntitiesDriver(_android);
      final answer = Completer<EntityPick?>();
      var asked = 0;
      Future<EntityPick?> ask() {
        asked++;
        return answer.future;
      }

      final picks = [for (var i = 0; i < 5; i++) driver.tool.pick(ask)];
      expect(asked, 1);
      expect(driver.state.isPicking, isTrue);
      answer.complete(_pick);
      expect((await Future.wait(picks)).nonNulls, hasLength(1));
      expect(driver.entities, hasLength(1));
      expect(driver.state.isPicking, isFalse);
      expect(await driver.tool.pick(() async => null), isNull);
      expect(driver.entities, hasLength(1));
    });

    test('a request that fails leaves the next one free', () async {
      final driver = EntitiesDriver(_android);
      await expectLater(
        driver.tool.pick(() async => throw StateError('no panel')),
        throwsStateError,
      );
      expect(driver.state.isPicking, isFalse);
      expect(await driver.tool.pick(() async => _pick), isNotNull);
    });

    test('an answer after the end is ignored', () async {
      final driver = EntitiesDriver(_android);
      final answer = Completer<EntityPick?>();
      final pick = driver.tool.pick(() => answer.future);
      driver.tool.dispose();
      answer.complete(_pick);
      expect(await pick, isNull);
    });

    test('an answer during a drag is not lost', () {
      final driver = EntitiesDriver(_android, entities: [sticker])
        ..down(_at)
        ..move(_at + const Offset(56, 0))
        ..tool.add(_pick);
      expect(driver.entities, hasLength(2));
      expect(driver.steps, hasLength(2));
      driver.move(_at);
      expect(driver.at(), _at + const Offset(40, 0));
    });

    test('stops at the policy\'s most', () {
      final driver = EntitiesDriver(_android.copyWith(maxEntities: 2))
        ..tool.add(_pick)
        ..tool.add(_pick);
      expect(driver.tool.canAdd, isFalse);
      expect(driver.tool.add(_pick), isNull);
      driver.tool
        ..duplicate()
        ..addText()
        ..openMenu();
      expect(driver.entities, hasLength(2));
      expect(driver.menu!.commands, isNot(contains(EntityCommand.duplicate)));
    });
  });

  group('commands', () {
    test('a copy stands beside, in front and selected', () {
      final driver = EntitiesDriver(_android, entities: [text])
        ..tool.select(text.id)
        ..tool.duplicate();
      final copy = driver.entities.last as EditEntity$Text;
      expect(copy.id, isNot(text.id));
      expect(copy.placement.center, SourcePoint(1400, 1600));
      expect(copy.text, 'Hello');
      expect(driver.state.selected, copy.id);
      expect(driver.steps, hasLength(1));
    });

    test('copies never leave the picture', () {
      final driver = EntitiesDriver(_android, entities: [sticker])
        ..tool.select(sticker.id);
      for (var i = 0; i < 20; i++) {
        driver.tool.duplicate();
      }
      for (final entity in driver.entities) {
        final center = entity.placement.center;
        expect(center.x, inInclusiveRange(0, 4000));
        expect(center.y, inInclusiveRange(0, 3000));
      }
    });

    test('a photo has no copy and no flip, a text no flip', () {
      final photo = EntitiesDriver.photo();
      final driver = EntitiesDriver(_android, entities: [text, photo])
        ..tool.select(photo.id)
        ..tool.duplicate()
        ..tool.flip()
        ..tool.select(text.id);
      final before = driver.state.part;
      driver.tool.flip();
      expect(driver.state.part, before);
      expect(driver.entities, unorderedEquals([text, photo]));
    });

    test('flip mirrors it; twice is as it was', () {
      final driver = EntitiesDriver(_android, entities: [sticker])
        ..tool.select(sticker.id)
        ..tool.flip();
      expect(driver.entity().placement.mirrored, isTrue);
      driver.tool.flip();
      expect(driver.entity(), sticker);
      expect(driver.steps, hasLength(2));
    });

    test('forward brings it in front of the others', () {
      final other = EntitiesDriver.sticker(id: 'other');
      final driver =
          EntitiesDriver(EntitiesPolicy.$IOS, entities: [sticker, other])
            ..tool.select(sticker.id)
            ..tool.openMenu()
            ..tool.run(EntityCommand.bringForward);
      expect(driver.entities, [other, sticker]);
      expect(driver.steps, hasLength(1));
      driver.tool.openMenu();
      expect(
        driver.menu!.commands,
        isNot(contains(EntityCommand.bringForward)),
      );
    });

    test('a burst on a menu item is one', () {
      final driver = EntitiesDriver(_android, entities: [sticker])
        ..tool.select(sticker.id)
        ..tool.openMenu();
      for (var i = 0; i < 5; i++) {
        driver.tool.run(EntityCommand.duplicate);
      }
      expect(driver.entities, hasLength(2));
    });

    test('a look is chosen outside: the menu closes and says so', () {
      final driver = EntitiesDriver(EntitiesPolicy.$Desktop, entities: [text])
        ..tool.select(text.id)
        ..tool.openMenu();
      expect(driver.tool.run(EntityCommand.typeface), isFalse);
      expect(driver.menu, isNull);
    });

    test('nothing gets through while a finger moves an entity', () {
      final driver = EntitiesDriver(_android, entities: [sticker])
        ..down(_at)
        ..move(_at + const Offset(56, 0));
      final before = driver.state;
      driver.tool
        ..remove()
        ..duplicate()
        ..flip()
        ..addText()
        ..select(null)
        ..openMenu()
        ..nextStyle();
      expect(driver.state, before);
    });

    test('deleting the last one leaves no part', () {
      final driver = EntitiesDriver(_android, entities: [sticker])
        ..tool.select(sticker.id)
        ..tool.remove()
        ..tool.remove();
      expect(driver.state.part, isNull);
      expect(driver.state.selected, isNull);
      expect(driver.steps, [null]);
    });
  });

  group('a text', () {
    test('new: in edit, in the part once it says something, one step', () {
      final driver = EntitiesDriver(_android);
      for (var i = 0; i < 5; i++) {
        driver.tool.addText();
      }
      expect(driver.state.part, isNull);
      final phase = driver.phase as EntitiesPhase$Editing;
      expect(phase.isNew, isTrue);
      expect(phase.text.size, closeTo(1 / 9, 1e-5));
      expect(phase.text.maxWidth, 3980);
      driver.tool
        ..editText('H')
        ..editText('Hi');
      expect(driver.entities, hasLength(1));
      expect(driver.state.partUnderEdit, isNull);
      expect(driver.steps, isEmpty);
      driver.tool.commitEdit();
      expect(driver.steps, [driver.state.part]);
      expect(driver.state.partUnderEdit, driver.state.part);
      expect(driver.state.selected, phase.id);
    });

    test('left empty is gone: no step for a new one, one for an old', () {
      final fresh = EntitiesDriver(_android)
        ..tool.addText()
        ..tool.editText('  ')
        ..tap(const Offset(20, 20));
      expect(fresh.state.part, isNull);
      expect(fresh.state.selected, isNull);
      expect(fresh.steps, isEmpty);

      final old = EntitiesDriver(_android, entities: [text])
        ..tool.startEdit(text.id)
        ..tool.editText('')
        ..tap(const Offset(300, 200));
      expect(old.steps, [null]);
    });

    test('a tap beside commits and is swallowed, also on another entity', () {
      final other = EntitiesDriver.sticker(
        id: 'other',
        at: const Offset(300, 200),
      );
      final driver = EntitiesDriver(_android, entities: [other, text])
        ..tool.startEdit(text.id)
        ..tool.editText('Bye')
        ..tap(const Offset(300, 200));
      expect(driver.state.selected, isNull);
      expect((driver.entity('text') as EditEntity$Text).text, 'Bye');
      expect(driver.steps, hasLength(1));
    });

    test('cancelled is as it was, its look too', () {
      final driver = EntitiesDriver(_android, entities: [text])
        ..tool.startEdit(text.id)
        ..tool.editText('Bye')
        ..tool.nextStyle();
      expect(driver.tool.back(), isTrue);
      expect(driver.entities, [text]);
      expect(driver.phase, const EntitiesPhase$Idle());
      expect(driver.steps, isEmpty);

      final fresh = EntitiesDriver(_android)
        ..tool.addText()
        ..tool.editText('x')
        ..tool.cancelEdit();
      expect(fresh.state.part, isNull);
      expect(fresh.steps, isEmpty);
    });

    test('a look is a step each; a dragged control only at its end', () {
      final driver = EntitiesDriver(_android, entities: [text])
        ..tool.select(text.id)
        ..tool.restyle(align: EntityTextAlign.end)
        ..tool.restyle(typeface: const TypefaceKey('serif'));
      expect(driver.steps, hasLength(2));
      for (var i = 1; i < 10; i++) {
        driver.tool.restyle(size: i / 10, isDone: false);
      }
      expect(driver.steps, hasLength(2));
      driver.tool.restyle(size: 1);
      expect(driver.steps, hasLength(3));
      final changed = driver.entity('text') as EditEntity$Text;
      expect(changed.size, closeTo(2 / 9, 1e-5), reason: 'the policy\'s most');
      expect(changed.align, EntityTextAlign.end);
    });

    test('starts as large as the policy says, on any shape of a picture', () {
      const shapes = [
        MediaDimensions(1600, 900),
        MediaDimensions(900, 1600),
        MediaDimensions(3000, 600),
      ];
      for (final MediaDimensions(:width, :height) in shapes) {
        final shorter = width < height ? width : height;
        for (final (policy, pixels) in [
          (EntitiesPolicy.$Android, width / 9),
          (EntitiesPolicy.$IOS, width / 9),
          (EntitiesPolicy.$Web, width / 9),
          (EntitiesPolicy.$Desktop, shorter / 15),
        ]) {
          final entities = EntitiesController(
            source: MediaDimensions(width, height),
            policy: policy,
          )..addText();
          addTearDown(entities.dispose);
          final text = entities.selected! as EditEntity$Text;
          expect(text.size * width, closeTo(pixels, .01), reason: '$policy');
          expect(text.style, EntityTextStyle.filled);
        }
      }
    });

    test('the next one looks like the last choices', () {
      final driver = EntitiesDriver(_android)
        ..tool.restyle(
          style: EntityTextStyle.plain,
          color: const EditColor(0xFFFF0000),
        )
        ..tool.addText();
      final made = (driver.phase as EntitiesPhase$Editing).text;
      expect(made.style, EntityTextStyle.plain);
      expect(made.color, const EditColor(0xFFFF0000));
      expect(driver.tool.look.style, EntityTextStyle.plain);
      expect(driver.steps, isEmpty);
    });

    test('is measured by the render when nobody else says how large', () {
      final tool = EntitiesController(
        source: EntitiesDriver.picture,
        part: EntitiesPart([text]),
        policy: _android,
      )..viewChanged(EntitiesDriver.whole);
      addTearDown(tool.dispose);
      tool.select(text.id);
      final one = tool.scene.value!.selection!.size;
      tool
        ..startEdit()
        ..editText('Hello\nHello');
      final two = tool.scene.value!.selection!.size;
      expect(one.width, greaterThan(0));
      expect(two.width, one.width);
      expect(two.height, one.height * 2);
    });
  });

  group('restore', () {
    test('takes the part as it is: no step, the selection while it lasts', () {
      final driver = EntitiesDriver(_android, entities: [sticker, text])
        ..tool.select(text.id)
        ..tool.restore(EntitiesPart([text]));
      expect(driver.state.selected, text.id);
      expect(driver.entities, [text]);
      driver.tool.restore(null);
      expect(driver.state.selected, isNull);
      expect(driver.state.part, isNull);
      expect(driver.steps, isEmpty);
    });

    test('drops a drag and a text being typed', () {
      final driver = EntitiesDriver(_android, entities: [sticker])
        ..down(_at)
        ..move(_at + const Offset(80, 0))
        ..tool.restore(EntitiesPart([sticker]))
        ..move(_at + const Offset(100, 0))
        ..up(_at);
      expect(driver.entities, [sticker]);
      driver.tool
        ..addText()
        ..editText('x')
        ..restore(null);
      expect(driver.state.part, isNull);
      expect(driver.phase, const EntitiesPhase$Idle());
      expect(driver.steps, isEmpty);
    });
  });

  test('leaving the canvas keeps what was typed', () {
    final driver = EntitiesDriver(_android, entities: [text])
      ..tool.startEdit(text.id)
      ..tool.editText('Bye')
      ..tool.viewChanged(null);
    expect(driver.steps, hasLength(1));
    expect(driver.tool.scene.value, isNull);
    expect(driver.down(_at), isFalse);
  });

  test('back leaves one level at a time', () {
    final driver = EntitiesDriver(_android, entities: [text])
      ..tool.select(text.id)
      ..tool.openMenu();
    expect(driver.tool.back(), isTrue);
    expect(driver.menu, isNull);
    expect(driver.tool.back(), isTrue);
    expect(driver.state.selected, isNull);
    expect(driver.tool.back(), isFalse);
  });

  group('the colour of the last text', () {
    const teal = EditColor(0xFF008080);
    const pink = EditColor(0xFFFF66AA);
    EntitiesController open(EditorMemory memory, {EntityTextLook? look}) {
      final entities = EntitiesController(
        source: const MediaDimensions(400, 300),
        memory: memory,
        look: look,
      );
      addTearDown(entities.dispose);
      return entities;
    }

    test('is that of the next one, the next time too', () async {
      final memory = FakeEditorMemory();
      open(memory)
        ..restyle(color: pink, isDone: false)
        ..restyle(color: teal);
      await pumpEventQueue();
      expect(memory.values, {'text.color': 'FF008080'});

      final next = open(memory);
      await pumpEventQueue();
      expect(next.look.color, teal);
    });

    test("gives way to the user's choice and to the host's look", () async {
      final memory = FakeEditorMemory({'text.color': 'FF008080'});
      final chosen = open(memory)..restyle(color: pink);
      final given = open(memory, look: const EntityTextLook(color: pink));
      await pumpEventQueue();

      expect(chosen.look.color, pink);
      expect(given.look.color, pink);
    });
  });
}
