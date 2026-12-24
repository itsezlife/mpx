import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'entities_driver.dart';

/// The platforms of the behaviour table, a column each; a browser has one for
/// a mouse and one for a finger.
enum _On {
  android(EditPlatform.android, EditInputClass.touch),
  iOS(EditPlatform.iOS, EditInputClass.touch),
  desktop(EditPlatform.desktop, EditInputClass.pointer),
  web(EditPlatform.web, EditInputClass.pointer),
  webTouch(EditPlatform.web, EditInputClass.touch);

  const _On(this.platform, this.input);

  final EditPlatform platform;
  final EditInputClass input;

  EntitiesPolicy get policy => EntitiesPolicy.forEnvironment(
    EditEnvironment(
      platform: platform,
      width: EditWidthClass.narrow,
      input: input,
    ),
  );
}

/// One row: what a trigger gives on each platform.
void _row<T>(
  String trigger, {
  required T android,
  required T iOS,
  required T desktop,
  required T web,
  required T webTouch,
  required T Function(EntitiesDriver Function([List<EditEntity> entities]) on)
  read,
}) {
  final expected = {
    _On.android: android,
    _On.iOS: iOS,
    _On.desktop: desktop,
    _On.web: web,
    _On.webTouch: webTouch,
  };
  for (final MapEntry(key: platform, :value) in expected.entries) {
    test('$trigger: ${platform.name}', () {
      final result = read(
        ([entities = const []]) =>
            EntitiesDriver(platform.policy, entities: entities),
      );
      expect(result, value);
    });
  }
}

const _at = Offset(100, 120);

/// What the menu of [entity], alone or under another one, offers.
String _menuOf(EntitiesDriver Function([List<EditEntity>]) on, EditEntity it) {
  final driver = on([it, EntitiesDriver.sticker(id: 'other', at: Offset.zero)])
    ..tool.select(it.id)
    ..tool.openMenu();
  return driver.menu!.commands.map((command) => command.name).join(' ');
}

void main() {
  final sticker = EntitiesDriver.sticker();
  final text = EntitiesDriver.text();

  _row(
    'a new picture, wide, square and tall, over one of 400 x 300',
    android: '150x75 150x150 75x150',
    iOS: '150x75 150x150 75x150',
    // Half of the width, or of the height for one that is not wide.
    desktop: '200x100 150x150 75x150',
    web: '150x75 150x150 75x150',
    webTouch: '150x75 150x150 75x150',
    read: (on) => [
      for (final size in [
        SourceSize(200, 100),
        SourceSize(100, 100),
        SourceSize(100, 200),
      ])
        () {
          final tool = on().tool
            ..add(EntityPick.photo(asset: RecipeAssetId('a.png'), size: size));
          final seen = tool.scene.value!.selection!.size;
          return '${seen.width.round()}x${seen.height.round()}';
        }(),
    ].join(' '),
  );

  // --- The entity menu --------------------------------------------------------

  _row(
    'a tap on the selected entity opens the menu',
    android: true,
    iOS: true,
    desktop: false,
    web: false,
    webTouch: false,
    read: (on) {
      final driver = on([sticker])..tap(_at);
      expect(driver.menu, isNull, reason: 'the first tap selects');
      expect(driver.state.selected, sticker.id);
      driver.tap(_at);
      return driver.menu != null;
    },
  );

  _row(
    'a long press opens the menu, in ms',
    android: 500,
    iOS: 500,
    desktop: null,
    web: null,
    webTouch: 500,
    read: (on) {
      final driver = on([sticker])..down(_at);
      for (var passed = 0; passed < 2000; passed += 10) {
        if (driver.menu != null) return passed;
        driver.pass(10);
      }
      return null;
    },
  );

  _row(
    'a right click opens the menu',
    android: false,
    iOS: false,
    desktop: true,
    web: true,
    webTouch: true,
    read: (on) => (on([sticker])..rightClick(_at)).menu != null,
  );

  _row(
    'the menu of a sticker under another entity',
    android: 'delete flip duplicate',
    iOS: 'delete flip duplicate',
    desktop: 'delete flip duplicate',
    web: 'delete flip duplicate',
    webTouch: 'delete flip duplicate',
    read: (on) => _menuOf(on, sticker).replaceAll(' bringForward', ''),
  );

  _row(
    'the menu offers to move an entity forward',
    android: false,
    iOS: true,
    desktop: false,
    web: false,
    webTouch: false,
    read: (on) => _menuOf(on, sticker).contains('bringForward'),
  );

  _row(
    'the menu of a text',
    android: 'delete edit duplicate',
    iOS: 'delete edit bringForward duplicate',
    desktop: 'style typeface align edit duplicate delete',
    web: 'delete edit duplicate style typeface align',
    webTouch: 'delete edit duplicate style typeface align',
    read: (on) => _menuOf(on, text),
  );

  _row(
    'the menu of a photo',
    android: 'delete',
    iOS: 'delete bringForward',
    desktop: 'delete',
    web: 'delete',
    webTouch: 'delete',
    read: (on) => _menuOf(on, EntitiesDriver.photo()),
  );

  _row(
    'selecting brings to the front',
    android: true,
    iOS: false,
    desktop: true,
    web: true,
    webTouch: true,
    read: (on) {
      final driver = on([
        sticker,
        EntitiesDriver.sticker(id: 'other', at: const Offset(300, 100)),
      ])..tap(_at);
      return driver.entities.last.id == sticker.id;
    },
  );

  // --- Text -------------------------------------------------------------------

  _row(
    'the text styles, in the order one button cycles them',
    android: 4,
    iOS: 4,
    desktop: 4,
    web: 4,
    webTouch: 4,
    read: (on) {
      final driver = on([text])..tool.select(text.id);
      final seen = <EntityTextStyle>{};
      for (var i = 0; i < 10; i++) {
        seen.add((driver.entity('text') as EditEntity$Text).style);
        driver.tool.nextStyle();
      }
      return seen.length;
    },
  );

  _row(
    'a double click edits a text',
    android: false,
    iOS: false,
    desktop: true,
    web: true,
    webTouch: false,
    read: (on) {
      final driver = on([text])
        ..tap(_at)
        ..pass(100)
        ..tap(_at);
      return driver.phase is EntitiesPhase$Editing;
    },
  );

  _row(
    'the menu edits a text',
    android: true,
    iOS: true,
    desktop: true,
    web: true,
    webTouch: true,
    read: (on) {
      final driver = on([text])
        ..tool.select(text.id)
        ..tool.openMenu()
        ..tool.run(EntityCommand.edit);
      return driver.phase is EntitiesPhase$Editing;
    },
  );

  // --- Snapping ---------------------------------------------------------------

  _row(
    'the furthest from the centre that snaps',
    android: 12,
    iOS: 8,
    desktop: 12,
    web: 12,
    webTouch: 12,
    read: (on) {
      for (var gap = 30; gap > 0; gap--) {
        final driver = on([sticker])
          ..drag(_at, Offset(100.0 - gap, 0))
          ..pass(400);
        if (driver.at().dx == 200) return gap;
      }
      return 0;
    },
  );

  _row(
    'the wait and the way to the centre, in ms',
    android: const (250, 150),
    iOS: const (0, 0),
    desktop: const (250, 150),
    web: const (250, 150),
    webTouch: const (250, 150),
    read: (on) {
      final driver = on([sticker])
        ..drag(_at, const Offset(60, 0))
        ..pass(1000)
        ..move(_at + const Offset(95, 0));
      var wait = 0;
      while (driver.haptics(EntityHaptic.snap) == 0 && wait < 2000) {
        driver.pass(10);
        wait += 10;
      }
      var way = 0;
      while (driver.at().dx != 200 && way < 2000) {
        driver.pass(10);
        way += 10;
      }
      return (wait, way);
    },
  );

  _row(
    'the furthest a finger goes before the centre lets go',
    android: 12,
    iOS: 16,
    desktop: 12,
    web: 12,
    webTouch: 12,
    read: (on) {
      final driver = on([sticker])
        ..drag(_at, const Offset(100, 0))
        ..pass(500);
      for (var way = 1; way < 100; way++) {
        driver
          ..pass(100)
          ..move(_at + Offset(100.0 + way, 0))
          ..pass(200);
        if (driver.at().dx != 200) return way - 1;
      }
      return null;
    },
  );

  _row(
    'the centre catches again: 0.4 s and 1.5 s after it did',
    android: const (true, true),
    iOS: const (false, true),
    desktop: const (true, true),
    web: const (true, true),
    webTouch: const (true, true),
    read: (on) {
      bool again(int after) {
        final driver = on([sticker])
          ..drag(_at, const Offset(60, 0))
          ..pass(1000)
          ..move(_at + const Offset(100, 0))
          ..pass(300);
        final before = driver.haptics(EntityHaptic.snap);
        driver
          ..move(_at + const Offset(140, 0))
          ..pass(after)
          ..move(_at + const Offset(100, 0))
          ..pass(300);
        return driver.haptics(EntityHaptic.snap) > before;
      }

      return (again(100), again(1200));
    },
  );

  _row(
    'the padded edges snap: 8 at the side, 64 at the top',
    android: const Offset(48, 104),
    iOS: const Offset(54, 110),
    desktop: const Offset(48, 104),
    web: const Offset(48, 104),
    webTouch: const Offset(48, 104),
    read: (on) {
      final driver = on([sticker])
        ..drag(_at, const Offset(54, 110) - _at)
        ..pass(500);
      return driver.at();
    },
  );

  _row(
    'a snap is felt',
    android: 1,
    iOS: 1,
    desktop: 1,
    web: 1,
    webTouch: 1,
    read: (on) {
      final driver = on([sticker])
        ..drag(_at, const Offset(100, 0))
        ..pass(500);
      return driver.haptics(EntityHaptic.snap);
    },
  );

  _row(
    'a handle left near 45 and near 90 degrees',
    android: const (45.4, 90.0, 90.0),
    iOS: const (45.0, 90.0, 87.0),
    desktop: const (45.4, 90.0, 90.0),
    web: const (45.4, 90.0, 90.0),
    webTouch: const (45.4, 90.0, 90.0),
    read: (on) => (
      _turnedTo(on([sticker]), 45.4),
      _turnedTo(on([sticker]), 89.6),
      _turnedTo(on([sticker]), 87),
    ),
  );

  _row(
    'the furthest an upright entity is turned before it leaves 0',
    android: 12,
    // The slop of the handle.
    iOS: 2,
    // Its handle is nearer to the middle, on the entity.
    desktop: 11,
    web: 12,
    webTouch: 12,
    read: (on) {
      final driver = on([sticker])..tool.select(sticker.id);
      final box = driver.tool.scene.value!.selection!;
      driver.down(box.rightHandle);
      for (var degrees = 1; degrees < 45; degrees++) {
        driver
          ..pass(100)
          ..move(_around(box, degrees.toDouble()))
          ..pass(200);
        if (driver.entity().placement.angle != EditAngle.zero)
          return degrees - 1;
      }
      return null;
    },
  );
}

/// The angle of the sticker after its right handle went slowly to [degrees]
/// and stayed there.
double _turnedTo(EntitiesDriver driver, double degrees) {
  driver.tool.select(const EntityId('sticker'));
  final box = driver.tool.scene.value!.selection!;
  driver.down(box.rightHandle);
  final stops = (degrees * 5).ceil();
  for (var i = 1; i <= stops; i++) {
    driver
      ..pass(20)
      ..move(_around(box, degrees * i / stops));
  }
  driver
    ..pass(500)
    ..up(_around(box, degrees));
  return (driver.entity().placement.angle.degrees * 10).round() / 10;
}

Offset _around(EntityBox box, double degrees) =>
    box.center +
    Offset.fromDirection(
      degrees * math.pi / 180,
      (box.rightHandle - box.center).distance,
    );
