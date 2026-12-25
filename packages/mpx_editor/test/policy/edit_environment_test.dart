import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

void main() {
  test('a browser is the web on any system', () {
    for (final platform in TargetPlatform.values) {
      expect(EditPlatform.from(platform, web: true), EditPlatform.web);
    }
    expect(
      {
        for (final platform in TargetPlatform.values)
          platform: EditPlatform.from(platform, web: false),
      },
      {
        TargetPlatform.android: EditPlatform.android,
        TargetPlatform.fuchsia: EditPlatform.android,
        TargetPlatform.iOS: EditPlatform.iOS,
        TargetPlatform.macOS: EditPlatform.macOS,
        TargetPlatform.windows: EditPlatform.desktop,
        TargetPlatform.linux: EditPlatform.desktop,
      },
    );
  });

  test('another kind of pointer gives the environment for it; the same kind, '
      'or one that says nothing, none', () {
    const desk = EditEnvironment(
      platform: EditPlatform.web,
      width: EditWidthClass.wide,
      input: EditInputClass.pointer,
    );
    expect(
      desk.pointedWith(PointerDeviceKind.stylus),
      const EditEnvironment(
        platform: EditPlatform.web,
        width: EditWidthClass.wide,
        input: EditInputClass.touch,
      ),
    );
    expect(desk.pointedWith(PointerDeviceKind.trackpad), isNull);
    expect(desk.pointedWith(PointerDeviceKind.unknown), isNull);
  });

  test('a window is narrow up to 800 pixels', () {
    expect(EditWidthClass.fromWidth(390), EditWidthClass.narrow);
    expect(EditWidthClass.fromWidth(800), EditWidthClass.narrow);
    expect(EditWidthClass.fromWidth(800.5), EditWidthClass.wide);
  });

  test('a pen counts as touch, a trackpad as a pointer', () {
    expect(
      {
        for (final kind in PointerDeviceKind.values)
          kind: EditInputClass.fromKind(kind),
      },
      {
        PointerDeviceKind.touch: EditInputClass.touch,
        PointerDeviceKind.stylus: EditInputClass.touch,
        PointerDeviceKind.invertedStylus: EditInputClass.touch,
        PointerDeviceKind.mouse: EditInputClass.pointer,
        PointerDeviceKind.trackpad: EditInputClass.pointer,
        PointerDeviceKind.unknown: null,
      },
    );
  });
}
