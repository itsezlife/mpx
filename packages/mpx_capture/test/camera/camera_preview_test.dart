import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/testing.dart';

void main() {
  Widget preview(CameraSession session) => Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: SizedBox(
        width: 120,
        height: 240,
        child: CameraPreview(session: session),
      ),
    ),
  );

  final stub = find.byKey(const ValueKey('mpx-camera-stub'));
  final live = find.byKey(const ValueKey('mpx-camera-live'));

  // Whether a horizontal flip stands between [of] and the preview.
  bool flippedAbove(WidgetTester tester, Finder of) => tester
      .widgetList<Transform>(
        find.ancestor(of: of, matching: find.byType(Transform)),
      )
      .any((t) => t.transform.storage[0] == -1);

  bool liveMirrored(WidgetTester tester) => tester
      .widgetList<Transform>(
        find.descendant(of: live, matching: find.byType(Transform)),
      )
      .any((t) => t.transform.storage[0] == -1);

  double stubOpacity(WidgetTester tester) => tester
      .widgetList<Opacity>(
        find.ancestor(of: stub, matching: find.byType(Opacity)),
      )
      .map((o) => o.opacity)
      .fold(1, (a, b) => a * b);

  Future<(FakeCameraSessions, CameraSession)> open(WidgetTester tester) async {
    final sessions = FakeCameraSessions(textureId: 3, holdsSwitchFrames: true);
    final session = (await tester.runAsync(sessions.open))!;
    await tester.pumpWidget(preview(session));
    expect(stub, findsNothing);
    return (sessions, session);
  }

  for (final twice in [false, true]) {
    testWidgets(
      'a switch ${twice ? 'back to the back camera' : 'to the front camera'} '
      'covers the preview with the last frame as the user saw it (mirrored '
      'only as the old camera\'s frames were), blurred, until the new '
      'camera\'s frames, then fades it in 120 ms',
      (tester) async {
        final (sessions, session) = await open(tester);
        if (twice) {
          await tester.runAsync(session.switchCamera);
          sessions.current!.deliverSwitchFrames();
          await tester.pump(const Duration(milliseconds: 600));
          expect(liveMirrored(tester), isTrue);
        }
        await tester.runAsync(session.switchCamera);
        await tester.pump();
        expect(session.value.value.isSwitching, isTrue);
        expect(stub, findsOneWidget);
        // The old camera's look: the front one's frames were mirrored.
        expect(flippedAbove(tester, stub), twice);
        // Framed as the frames were: their own size under the same fit, so
        // the card shows the crop the user saw.
        expect(tester.getSize(stub), const Size(1080, 1920));
        expect(
          tester
              .widget<FittedBox>(
                find.ancestor(of: stub, matching: find.byType(FittedBox)),
              )
              .fit,
          BoxFit.cover,
        );
        // Blurred once into the picture: no filter is drawn under the
        // turn, where it would be drawn unevenly from frame to frame.
        expect(
          find.ancestor(of: stub, matching: find.byType(ImageFiltered)),
          findsNothing,
        );
        expect(stubOpacity(tester), 1);
        await tester.pump(const Duration(milliseconds: 600));
        expect(stubOpacity(tester), 1, reason: 'held until the frames');

        sessions.current!.deliverSwitchFrames();
        await tester.pump();
        expect(liveMirrored(tester), !twice);
        await tester.pump(const Duration(milliseconds: 60));
        expect(stubOpacity(tester), inExclusiveRange(0, 1));
        await tester.pump(const Duration(milliseconds: 70));
        expect(stub, findsNothing);
      },
    );
  }

  testWidgets('a pause covers the preview with the last frame, blurred; a '
      'resume keeps it until the frames come, then the live preview fades in '
      'over 180 ms', (tester) async {
    final (sessions, session) = await open(tester);
    await tester.runAsync(session.pause);
    await tester.pump();
    expect(stub, findsOneWidget);
    expect(
      find.ancestor(of: stub, matching: find.byType(ImageFiltered)),
      findsNothing,
      reason: 'blurred once into the picture',
    );
    await tester.runAsync(session.resume);
    await tester.pump(const Duration(milliseconds: 500));
    expect(stubOpacity(tester), 1, reason: 'no frames yet');
    sessions.current!.deliverSwitchFrames();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(stubOpacity(tester), inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 100));
    expect(stub, findsNothing);
  });

  testWidgets('the snapshot is the size the platform samples: 100 px wide '
      'for a switch, 80 for a pause', (tester) async {
    final (sessions, session) = await open(tester);
    await tester.runAsync(session.switchCamera);
    await tester.pump();
    expect(tester.widget<RawImage>(stub).image!.width, 100);
    sessions.current!.deliverSwitchFrames();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(session.pause);
    await tester.pump();
    expect(tester.widget<RawImage>(stub).image!.width, 80);
  });

  testWidgets('a preview under another page does not play a switch made '
      'there, nor when the page closes', (tester) async {
    final sessions = FakeCameraSessions(textureId: 3, holdsSwitchFrames: true);
    final session = await tester.runAsync(sessions.open);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Navigator(
          key: navigator,
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (context, _, _) => Center(
              child: SizedBox(
                width: 200,
                height: 300,
                child: CameraPreview(session: session!),
              ),
            ),
          ),
        ),
      ),
    );
    navigator.currentState!
        .push(
          PageRouteBuilder<void>(
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (context, _, _) =>
                const ColoredBox(color: Color(0xFF000000)),
          ),
        )
        .ignore();
    await tester.pump();
    await tester.pump();
    await tester.runAsync(session!.switchCamera);
    await tester.pump(const Duration(milliseconds: 200));
    sessions.current!.deliverSwitchFrames();
    await tester.pump(const Duration(seconds: 1));
    navigator.currentState!.pop();
    final turned = <double>[];
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      for (final t in tester.widgetList<Transform>(find.byType(Transform))) {
        // A turn about the vertical axis has a perspective entry.
        if (t.transform.storage[11] != 0) turned.add(t.transform.storage[0]);
      }
    }
    expect(turned, isEmpty, reason: 'no turn plays');
    expect(find.byKey(const ValueKey('mpx-camera-stub')), findsNothing);
  });

  for (final toFront in [true, false]) {
    testWidgets(
      'while the card turns ${toFront ? 'to the front' : 'to the '
                'back'} camera it is the only layer, filling what the preview filled',
      (tester) async {
        final sessions = FakeCameraSessions(
          textureId: 3,
          holdsSwitchFrames: true,
        );
        final session = await tester.runAsync(
          () => sessions.open(
            facing: toFront ? CameraFacing.back : CameraFacing.front,
          ),
        );
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: SizedBox(
                width: 180,
                height: 390,
                child: CameraPreview(session: session!),
              ),
            ),
          ),
        );
        final box = tester.getRect(find.byType(CameraPreview));
        await tester.runAsync(session.switchCamera);
        await tester.pump();
        final stub = find.byKey(const ValueKey('mpx-camera-stub'));
        for (var ms = 50; ms < 500; ms += 50) {
          await tester.pump(const Duration(milliseconds: 50));
          expect(
            find
                .byType(Texture)
                .evaluate()
                .where(
                  (e) =>
                      e.findAncestorWidgetOfExactType<Offstage>()?.offstage !=
                      true,
                ),
            isEmpty,
            reason: 'no live frames drawn at $ms ms',
          );
          expect(stub, findsOneWidget, reason: 'one card at $ms ms');
          // Untransformed, the card is the preview's own box.
          expect(
            tester
                .renderObject<RenderBox>(
                  find.byKey(const ValueKey('mpx-camera-stub-card')),
                )
                .size,
            box.size,
          );
        }
        sessions.current!.deliverSwitchFrames();
        await tester.pump(const Duration(milliseconds: 600));
        expect(
          find
              .byType(Texture)
              .evaluate()
              .where(
                (e) =>
                    e.findAncestorWidgetOfExactType<Offstage>()?.offstage !=
                    true,
              ),
          hasLength(1),
          reason: 'the live frames are back',
        );
      },
    );
  }

  for (final toFront in [true, false]) {
    testWidgets(
      'frames back while the card turns ${toFront ? 'to the front' : 'to the '
                'back'} camera wait for the turn: until it ends, every frame '
      'draws the card alone, as a plain picture',
      (tester) async {
        final sessions = FakeCameraSessions(
          textureId: 3,
          holdsSwitchFrames: true,
        );
        final session = await tester.runAsync(
          () => sessions.open(
            facing: toFront ? CameraFacing.back : CameraFacing.front,
          ),
        );
        await tester.pumpWidget(preview(session!));
        await tester.runAsync(session.switchCamera);
        await tester.pump();
        final turnedCard = find.byWidgetPredicate(
          (w) => w is Transform && w.transform.storage[11] != 0,
        );
        var ms = 0;
        for (; ms < 500; ms += 8) {
          // The new camera's first frame comes early in the turn.
          if (ms == 104) sessions.current!.deliverSwitchFrames();
          await tester.pump(const Duration(milliseconds: 8));
          if (turnedCard.evaluate().isEmpty) break;
          expect(
            find
                .byType(Texture)
                .evaluate()
                .where(
                  (e) =>
                      e.findAncestorWidgetOfExactType<Offstage>()?.offstage !=
                      true,
                ),
            isEmpty,
            reason: 'no live frames drawn at $ms ms',
          );
          expect(stub, findsOneWidget, reason: 'the card at $ms ms');
          expect(stubOpacity(tester), 1, reason: 'held whole at $ms ms');
          expect(
            find.descendant(
              of: turnedCard,
              matching: find.byType(ImageFiltered),
            ),
            findsNothing,
            reason: 'no filter under the turn at $ms ms',
          );
        }
        expect(ms, greaterThan(400), reason: 'the turn ran to its end');
        await tester.pump(const Duration(milliseconds: 60));
        expect(stubOpacity(tester), inExclusiveRange(0, 1));
        await tester.pump(const Duration(milliseconds: 100));
        expect(stub, findsNothing);
        expect(liveMirrored(tester), toFront);
      },
    );
  }

  testWidgets('the turn keeps its card within a little of the preview: the eye '
      'stands four heights away', (tester) async {
    final sessions = FakeCameraSessions(textureId: 3, holdsSwitchFrames: true);
    final session = await tester.runAsync(sessions.open);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 360,
            height: 780,
            child: CameraPreview(session: session!),
          ),
        ),
      ),
    );
    await tester.runAsync(session.switchCamera);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final turn = tester
        .widgetList<Transform>(find.byType(Transform))
        .firstWhere((t) => t.transform.storage[11] != 0);
    // The card's corners, from its centre: the near edge grows by less than
    // 15 % of the height (the eye at four heights), where an eye at 1000
    // grew it past the screen.
    for (final corner in const [Offset(180, 390), Offset(-180, 390)]) {
      final at = MatrixUtils.transformPoint(turn.transform, corner);
      expect(at.dy.abs(), lessThan(390 * 1.15));
    }
    sessions.current!.deliverSwitchFrames();
    await tester.pump(const Duration(milliseconds: 600));
  });

  // The session reports the turn that stands its frames upright in the
  // interface as it is now; the preview takes each one at once, also the
  // half turns between the two landscapes, and while a video records.
  group('the preview follows each turn of the interface', () {
    // From quarter turns -> to quarter turns, recording or not.
    const table = [
      (from: 1, to: 0, recording: false), // landscape -> portrait
      (from: 0, to: 1, recording: false), // portrait -> landscape
      (from: 0, to: 3, recording: false), // portrait -> other landscape
      (from: 1, to: 3, recording: false), // landscape -> other landscape
      (from: 3, to: 1, recording: false),
      (from: 0, to: 2, recording: false), // upside down
      (from: 1, to: 0, recording: true),
    ];
    int shownTurns(WidgetTester tester) {
      final turned = find.descendant(
        of: live,
        matching: find.byType(RotatedBox),
      );
      if (turned.evaluate().isEmpty) return 0;
      return tester.widget<RotatedBox>(turned).quarterTurns;
    }

    for (final row in table) {
      testWidgets(
        '${row.from} -> ${row.to}${row.recording ? ' while recording' : ''}',
        (tester) async {
          final sessions = FakeCameraSessions(textureId: 3);
          final session = (await tester.runAsync(sessions.open))!;
          final fake = sessions.current!..turnInterface(row.from);
          await tester.pumpWidget(preview(session));
          expect(shownTurns(tester), row.from);
          final directory = row.recording
              ? (await tester.runAsync(
                  () => Directory.systemTemp.createTemp('mpx_turn_'),
                ))!
              : null;
          if (directory != null) {
            await tester.runAsync(
              () => session.startRecording(
                outputPath: '${directory.path}/video.mp4',
              ),
            );
          }
          fake.turnInterface(row.to);
          await tester.pump();
          expect(shownTurns(tester), row.to);
          expect(session.value.value.quarterTurns, row.to);
          expect(stub, findsNothing);
          if (directory != null) {
            await tester.runAsync(session.stopRecording);
            await tester.runAsync(() => directory.delete(recursive: true));
          }
        },
      );
    }
  });

  group('a turn and the layout that lands in another frame', () {
    // The interface's new size and the session's turn come over different
    // channels; whichever lands first, no frame shows the live preview with
    // a turn of the other shape.
    const placeholder = ValueKey('mpx-camera-placeholder');
    Widget host(CameraSession session, {required bool landscape}) => MediaQuery(
      data: MediaQueryData(
        size: landscape ? const Size(800, 400) : const Size(400, 800),
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: CameraPreview(
          session: session,
          placeholder: const SizedBox.expand(key: placeholder),
        ),
      ),
    );

    int? shownTurns(WidgetTester tester) {
      if (live.evaluate().isEmpty) return null;
      final turned = find.descendant(
        of: live,
        matching: find.byType(RotatedBox),
      );
      if (turned.evaluate().isEmpty) return 0;
      return tester.widget<RotatedBox>(turned).quarterTurns;
    }

    // From quarter turns -> to quarter turns; landscape is an odd turn.
    const table = [
      (from: 0, to: 1), // portrait -> landscape
      (from: 0, to: 3), // portrait -> other landscape
      (from: 1, to: 0), // landscape -> portrait
      (from: 3, to: 0),
      (from: 1, to: 2), // landscape -> upside down
    ];
    for (final row in table) {
      for (final layoutFirst in [true, false]) {
        testWidgets('${row.from} -> ${row.to}, the '
            '${layoutFirst ? 'layout' : 'turn'} first: the placeholder stands '
            'in until both have landed', (tester) async {
          final sessions = FakeCameraSessions(textureId: 3);
          final session = (await tester.runAsync(sessions.open))!;
          final fake = sessions.current!
            ..turnInterface(row.from, landscape: row.from.isOdd);
          await tester.pumpWidget(host(session, landscape: row.from.isOdd));
          expect(shownTurns(tester), row.from);

          if (layoutFirst) {
            await tester.pumpWidget(host(session, landscape: row.to.isOdd));
          } else {
            fake.turnInterface(row.to, landscape: row.to.isOdd);
            await tester.pump();
          }
          expect(shownTurns(tester), isNull);
          expect(find.byKey(placeholder), findsOneWidget);

          if (layoutFirst) {
            fake.turnInterface(row.to, landscape: row.to.isOdd);
            await tester.pump();
          } else {
            await tester.pumpWidget(host(session, landscape: row.to.isOdd));
          }
          expect(shownTurns(tester), row.to);
          expect(find.byKey(placeholder), findsNothing);
        });
      }
    }

    testWidgets('a half turn keeps the shape: the preview stays live and '
        'takes the turn when it lands', (tester) async {
      final sessions = FakeCameraSessions(textureId: 3);
      final session = (await tester.runAsync(sessions.open))!;
      final fake = sessions.current!..turnInterface(1, landscape: true);
      await tester.pumpWidget(host(session, landscape: true));
      fake.turnInterface(3, landscape: true);
      await tester.pump();
      expect(shownTurns(tester), 3);
    });

    testWidgets('a platform that does not say the shape is never covered', (
      tester,
    ) async {
      final sessions = FakeCameraSessions(textureId: 3);
      final session = (await tester.runAsync(sessions.open))!;
      sessions.current!.turnInterface(0);
      await tester.pumpWidget(host(session, landscape: true));
      expect(shownTurns(tester), 0);
    });
  });
}
