import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../session/session_driver.dart';
import '../shell/surface_driver.dart';
import 'skin_finders.dart';

/// Shows the preset look around a photo, on a screen of a given width.
extension SkinTester on WidgetTester {
  static const EditBrief photo = EditBrief(
    tools: {...SessionDriver.photoTools, EditTool.blur, EditTool.curves},
    hdOutput: OutputSpec(),
  );

  static const EditBrief avatar = EditBrief(
    tools: {...SessionDriver.photoTools, EditTool.blur, EditTool.curves},
    frame: CropFrame.locked(ratio: 1),
    hdOutput: OutputSpec(),
  );

  Future<SurfaceDriver> openSkin({
    double width = 390,
    double height = 780,
    double text = 1,
    TextDirection direction = TextDirection.ltr,
    EditPlatform platform = EditPlatform.android,
    EditBrief brief = photo,
    EditSlots slots = const EditSlots(),
    EditorSkin skin = const EditorSkin(),
    EditPolicy Function(EditPolicy preset)? policy,
  }) async {
    final driver = (await runAsync(
      () => SurfaceDriver.open(brief: brief, platform: platform, slots: slots),
    ))!;
    await showSkin(
      driver,
      width: width,
      height: height,
      text: text,
      direction: direction,
      skin: skin,
      policy: policy,
    );
    return driver;
  }

  /// Shows the preset look around what [driver] has open.
  Future<void> showSkin(
    SurfaceDriver driver, {
    double width = 390,
    double height = 780,
    double text = 1,
    TextDirection direction = TextDirection.ltr,
    EditorSkin skin = const EditorSkin(),
    EditPolicy Function(EditPolicy preset)? policy,
    ValueListenable<QualityPreviewPhase>? quality,
  }) async {
    view
      ..physicalSize = Size(width, height)
      ..devicePixelRatio = 1;
    addTearDown(view.reset);
    await pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(text)),
          child: Directionality(textDirection: direction, child: child!),
        ),
        home: EditorTextCheck.unrooted(
          EditSurface(
            controller: driver.surface,
            skin: skin,
            policy: policy,
            qualityPreview: quality,
          ),
        ),
      ),
    );
    await pumpAndSettle();
  }

  Future<void> goInto(SurfaceDriver driver, EditTool tool) async {
    expect(driver.surface.enter(tool), isTrue);
    await pumpAndSettle();
  }

  /// Taps the button [label] three times before a frame comes.
  Future<void> burst(String label) async {
    final center = getCenter(findPress(label).hitTestable());
    for (var i = 0; i < 3; i++) {
      await tapAt(center);
    }
    await pumpAndSettle();
  }

  /// The haptics asked for from here on.
  List<Object?> haptics() {
    final asked = <Object?>[];
    void listen(Future<Object?> Function(MethodCall)? handler) => binding
        .defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, handler);
    listen((call) async {
      if (call.method == 'HapticFeedback.vibrate') asked.add(call.arguments);
      return null;
    });
    addTearDown(() => listen(null));
    return asked;
  }
}
