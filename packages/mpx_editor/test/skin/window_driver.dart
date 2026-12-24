import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../shell/surface_driver.dart';
import 'skin_driver.dart';

/// Shows a photo in the window form and plays a mouse over it.
extension WindowTester on WidgetTester {
  /// What a desktop's chat asks of a photo.
  static const EditBrief photo = EditBrief(
    tools: {
      EditTool.frame,
      EditTool.mirror,
      EditTool.turn,
      EditTool.ratios,
      EditTool.brush,
      EditTool.shapes,
      EditTool.text,
      EditTool.stickers,
    },
  );

  static const EditorSkin window = EditorSkin(EditorLook.$Desktop);

  Future<SurfaceDriver> openPaint({
    EditTool? tool = EditTool.brush,
    double width = 1200,
    double height = 780,
    EditBrief brief = photo,
    EditorSkin skin = window,
    EditSlots slots = const EditSlots(),
    EditPolicy policy = EditPolicy.$Desktop,
    EditPlatform platform = EditPlatform.macOS,
  }) async {
    final driver = await openSkin(
      width: width,
      height: height,
      brief: brief,
      platform: platform,
      skin: skin,
      slots: slots,
      policy: (_) => policy,
    );
    if (tool != null) await goInto(driver, tool);
    return driver;
  }

  /// A mouse at [at] with no button down.
  Future<TestGesture> mouse([Offset at = const Offset(600, 5)]) async {
    final mouse = await createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: at);
    addTearDown(mouse.removePointer);
    await pump();
    return mouse;
  }

  /// The colour of the picture on the screen is not looked at here: only what
  /// the size line paints.
  RenderObject get sizeLine => renderObject(
    find.descendant(
      of: find.byType(EditorWindowDrawSize),
      matching: find.byType(CustomPaint),
    ),
  );
}
