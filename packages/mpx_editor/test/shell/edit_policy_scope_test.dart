import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

void main() {
  late EditPolicy seen;

  Widget reader({bool web = false, EditPolicy Function(EditPolicy)? policy}) =>
      Builder(
        builder: (context) {
          seen = EditPolicyScope.resolve(context, policy: policy, web: web);
          return const SizedBox.expand();
        },
      );

  Widget host(Widget child, {TargetPlatform platform = TargetPlatform.linux}) =>
      MaterialApp(
        theme: ThemeData(platform: platform),
        home: child,
      );

  void resize(WidgetTester tester, double width) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 700);
  }

  testWidgets('a browser window follows its width live', (tester) async {
    addTearDown(tester.view.reset);
    resize(tester, 1200);
    await tester.pumpWidget(host(reader(web: true)));
    expect(seen, EditPolicy.$Web);

    resize(tester, 500);
    await tester.pump();

    expect(seen.environment.platform, EditPlatform.web);
    expect(seen.environment.width, EditWidthClass.narrow);
    expect(seen.environment.input, EditInputClass.pointer);
    expect(seen.undo, EditUndoScope.everywhere);
  });

  testWidgets('a browser follows what the user points with', (tester) async {
    await tester.pumpWidget(
      host(EditInputClassScope(child: reader(web: true))),
    );
    expect(seen.environment.input, EditInputClass.pointer);

    final finger = await tester.startGesture(const Offset(10, 10));
    await tester.pump();
    expect(seen.environment.input, EditInputClass.touch);
    await finger.up();

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await tester.pump();
    expect(
      seen.environment.input,
      EditInputClass.touch,
      reason: 'a mouse plugged in is not a mouse in use',
    );
    await mouse.moveTo(const Offset(20, 20));
    await tester.pump();
    expect(seen.environment.input, EditInputClass.pointer);
  });

  testWidgets('without a scope the input class is the platform\'s', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(reader(web: true), platform: TargetPlatform.android),
    );

    expect(seen.environment.platform, EditPlatform.web);
    expect(seen.environment.input, EditInputClass.touch);
  });

  testWidgets('a scope changes the preset, the editor\'s own policy last', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        EditPolicyScope(
          policy: (preset) => preset.copyWith(
            undo: EditUndoScope.everywhere,
            turnedOff: {EditTool.text},
          ),
          child: reader(
            policy: (preset) => preset.copyWith(turnedOff: {EditTool.brush}),
          ),
        ),
        platform: TargetPlatform.iOS,
      ),
    );

    expect(seen.asksOnClose, isTrue, reason: 'the platform\'s own');
    expect(seen.undo, EditUndoScope.everywhere);
    expect(seen.turnedOff, {EditTool.brush});
  });
}
