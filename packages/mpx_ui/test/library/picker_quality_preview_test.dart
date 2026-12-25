import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_ui/mpx_ui.dart';

import 'picker_editor_driver.dart';

final LibraryAsset _video = PickerEditorDriver.video();
final LibraryAsset _other = PickerEditorDriver.video(1);
final MediaKey _key = PickerEditorDriver.keyOf(_video);

/// How far a preview is when something comes between.
enum _Stage { waiting, making, still, shown }

final List<PickerEditorDriver> _drivers = [];

/// A widget test whose editors are gone at its end, with their timers.
void _test(String name, Future<void> Function(WidgetTester tester) body) =>
    testWidgets(name, (tester) async {
      await body(tester);
      for (final driver in _drivers) {
        driver.editor.dispose();
      }
      _drivers.clear();
      await tester.pump();
    });

Future<PickerEditorDriver> _choosing(
  WidgetTester tester, {
  bool hasExcerpts = true,
}) async {
  final d = PickerEditorDriver(hasVideos: true, hasExcerpts: hasExcerpts);
  _drivers.add(d);
  await d.showVideo(tester);
  expect(d.tools.openQuality(), isTrue);
  return d;
}

Future<PickerEditorDriver> _at(WidgetTester tester, _Stage stage) async {
  final d = await _choosing(tester);
  d.tools.selectStep(d.tools.value.quality.steps.first);
  if (stage == _Stage.waiting) return d;
  await d.until(tester, () => d.excerpts.made.isNotEmpty);
  if (stage == _Stage.making) return d;
  d.excerpts.last.complete();
  await d.until(tester, () => d.desk.still?.isShown ?? false);
  expect(d.excerpts.made, hasLength(2));
  if (stage == _Stage.still) return d;
  d.excerpts.last.complete();
  await d.until(tester, () => d.desk.excerpt?.isShown ?? false);
  await d.until(tester, () => d.excerptPlayers.length == 1);
  expect(d.desk.still, isNull);
  return d;
}

void main() {
  _test('a choice is shown once its files are made, as it is sent', (
    tester,
  ) async {
    final d = await _choosing(tester);
    await d.goInto(tester, asset: _video);
    d
      ..draw()
      ..surface.accept();
    await d.untilIdle(tester);
    // It plays on after a tool, and the player here has no time of its own.
    expect(d.tools.isPlaying, isTrue);
    d.tools.togglePlay();
    expect(d.tools.openQuality(), isTrue);
    final step = d.tools.value.quality.steps.first;
    d.tools.selectStep(step);
    await d.until(tester, () => d.excerpts.made.isNotEmpty);

    final result = d.resultOf(_video)!;
    d.excerpts.last.complete();
    await d.until(tester, () => d.excerpts.made.length == 2);
    final [still, made] = d.excerpts.made;
    for (final one in [still, made]) {
      expect(one.source, '/clip.mp4');
      expect(one.edits.settings.videoStep, step);
      expect(one.edits.recipe, result.recipe);
      expect(one.edits.overlay, result.overlay);
      expect(one.edits.overlay, isNotNull);
      expect(one.edits.directory, '/edits');
    }
    expect(still.range.duration, lessThan(const Duration(milliseconds: 200)));
    expect(made.range.duration, const Duration(seconds: 5));
    expect(d.desk.excerpt, isNull);

    made.complete();
    await d.until(tester, () => d.desk.excerpt?.isShown ?? false);
    await d.until(tester, () => d.excerptPlayers.length == 1);
    expect(d.excerptPlayers.single.state.value.volume, 0);
  });

  _test('a burst of choices makes one, the last', (tester) async {
    final d = await _choosing(tester);
    final steps = d.tools.value.quality.steps;
    for (var round = 0; round < 4; round++) {
      for (final step in [steps[0], steps[2], steps[1]]) {
        d.tools.selectStep(step);
        await tester.pump(const Duration(milliseconds: 30));
      }
    }
    expect(d.excerpts.made, isEmpty);
    await d.until(tester, () => d.excerpts.made.isNotEmpty);
    await tester.pump(const Duration(seconds: 2));
    expect(d.excerpts.made.single.edits.settings.videoStep, steps[1]);
  });

  _test('back at the step that is saved, it is shown all the same', (
    tester,
  ) async {
    final d = await _at(tester, _Stage.shown);
    final steps = d.tools.value.quality.steps;
    d.tools
      ..selectStep(steps[1])
      ..selectStep(steps[0]);
    expect(d.desk.isUnsaved, isFalse);
    expect(d.desk.excerpt, isNull);
    await d.until(tester, () => d.desk.excerpt?.isShown ?? false);
    expect(d.excerpts.made, hasLength(2), reason: 'it was made before');
  });

  group('is ended, with all it held', () {
    final ways =
        <String, Future<void> Function(WidgetTester, PickerEditorDriver)>{
          'by another choice': (tester, d) async =>
              d.tools.selectStep(d.tools.value.quality.steps[1]),
          'when the steps are closed': (tester, d) async => d.desk.back(),
          'when a tool is entered': (tester, d) =>
              d.goInto(tester, asset: _video),
          'when the page turns': (tester, d) async =>
              d.editor.show(_other, policy: EditPolicy.$Android),
          'when the viewer closes': (tester, d) async => d.editor.closeDesk(),
          'when the edit is dropped': (tester, d) async => d.editor.drop(_key),
          'with the editor': (tester, d) async => d.editor.dispose(),
        };
    ways.forEach((name, take) {
      for (final stage in _Stage.values) {
        _test('$name, ${stage.name}', (tester) async {
          final d = await _at(tester, stage);
          final before = [...d.excerpts.made];
          await take(tester, d);
          // What was seen is kept for the case that it is chosen again.
          final kept = [
            if (name == 'by another choice' && stage == _Stage.shown)
              before.last,
          ];
          await d.until(
            tester,
            () => before.every(
              (excerpt) => excerpt.isHeld == kept.contains(excerpt),
            ),
          );
          await tester.pump();
          await tester.pump();
          expect(d.excerptPlayers, isEmpty);
          // The next choice makes its own, in its time.
          expect(d.excerpts.made, hasLength(before.length));
          if (name == 'with the editor') expect(d.lent, 0);
        });
      }
    });
  });

  group('in an editor of its own, without a page', () {
    Future<(PickerEditorDriver, EditSurfaceController)> open(
      WidgetTester tester, {
      bool hasExcerpts = true,
    }) async {
      final d = PickerEditorDriver(hasVideos: true, hasExcerpts: hasExcerpts);
      _drivers.add(d);
      late BuildContext page;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              page = context;
              return const SizedBox();
            },
          ),
        ),
      );
      d.editor.open(page, _video).ignore();
      EditSurface? shown() =>
          tester.widgetList<EditSurface>(find.byType(EditSurface)).firstOrNull;
      await d.until(
        tester,
        () => shown()?.controller.session.value is EditSessionState$Editing,
        hasWidget: true,
      );
      final surface = shown()!.controller;
      expect(surface.enter(EditTool.trim), isTrue);
      await d.until(tester, () => surface.value.isResting, hasWidget: true);
      return (d, surface);
    }

    // Null without one.
    bool? isShown(WidgetTester tester) =>
        tester.widget<EditCanvas>(find.byType(EditCanvas)).excerpt?.isShown;
    bool? isStillShown(WidgetTester tester) =>
        tester.widget<EditCanvas>(find.byType(EditCanvas)).still?.isShown;

    _test('a choice is shown over the picture, and its files go with it', (
      tester,
    ) async {
      final (d, surface) = await open(tester);
      final video = surface.session.video!;
      expect(video.openQuality(), isTrue);
      video.selectStep(video.value.quality.steps.first);
      await d.until(tester, () => d.excerpts.made.isNotEmpty, hasWidget: true);
      expect(
        d.excerpts.last.edits.settings.videoStep,
        video.value.quality.step,
      );
      expect(isShown(tester), isNull);

      d.excerpts.last.complete();
      await d.until(
        tester,
        () => isStillShown(tester) ?? false,
        hasWidget: true,
      );
      d.excerpts.last.complete();
      await d.until(tester, () => isShown(tester) ?? false, hasWidget: true);

      video.closeQuality();
      await tester.pump();
      expect(isShown(tester), isNull);
      await d.until(tester, () => !d.excerpts.last.isHeld, hasWidget: true);
      expect(d.excerptPlayers, isEmpty);

      surface.session.discard();
      await d.untilIdle(tester, hasWidget: true);
      await d.until(tester, () => d.lent == 0, hasWidget: true);
      expect(d.files.files, isEmpty);
      expect(d.resultOf(_video), isNull);
    });

    _test('its sign waits with the picture, and then plays it', (tester) async {
      final (d, surface) = await open(tester);
      final video = surface.session.video!;
      final sign = find.bySemanticsLabel('Play');
      final spinner = find.byType(MediaStatusControl);
      expect(sign, findsOneWidget);
      video.openQuality();
      await tester.pump();
      expect(sign, findsNothing);
      expect(spinner, findsOneWidget);
      await d.until(tester, () => d.excerpts.made.isNotEmpty, hasWidget: true);
      d.excerpts.last.complete();
      await d.until(
        tester,
        () => isStillShown(tester) ?? false,
        hasWidget: true,
      );
      d.excerpts.last.complete();
      await d.until(tester, () => isShown(tester) ?? false, hasWidget: true);
      await tester.pump();
      expect(spinner, findsNothing);
      await tester.tap(sign);
      await tester.pump(const Duration(milliseconds: 100));
      expect(video.isPlaying, isTrue);
      expect(sign, findsNothing);
      video.closeQuality();
      surface.session.discard();
      await d.until(tester, () => d.lent == 0, hasWidget: true);
    });

    _test('without a maker the original stays', (tester) async {
      final (d, surface) = await open(tester, hasExcerpts: false);
      final video = surface.session.video!..openQuality();
      video.selectStep(video.value.quality.steps.first);
      await tester.pump(const Duration(seconds: 1));
      expect(isShown(tester), isNull);
      expect(d.excerpts.made, isEmpty);
      surface.session.cancelTool();
      expect(surface.session.done(), isTrue);
      await d.until(tester, () => d.lent == 0, hasWidget: true);
      expect(d.resultOf(_video), isNotNull);
    });

    _test('the original stays until the excerpt of an editor that closes has '
        'gone', (tester) async {
      final (d, surface) = await open(tester);
      final video = surface.session.video!..openQuality();
      video.selectStep(video.value.quality.steps.first);
      await d.until(tester, () => d.excerpts.made.isNotEmpty, hasWidget: true);
      surface.session.cancelTool();
      expect(surface.session.done(), isTrue);
      await d.until(tester, () => d.lent == 0, hasWidget: true);
      expect(d.excerpts.last.isReleased, isTrue);
      expect(d.excerpts.made, hasLength(1));
    });
  });

  _test('the original stays until the excerpt has gone', (tester) async {
    final d = await _at(tester, _Stage.making);
    final excerpt = d.excerpts.last;
    d.editor.closeDesk();
    await d.until(tester, () => d.lent == 0);
    expect(excerpt.isReleased, isTrue);
  });

  _test('one that fails says nothing', (tester) async {
    final d = await _at(tester, _Stage.making);
    d.excerpts.last.fail();
    await d.until(tester, () => d.excerpts.made.length == 2);
    d.excerpts.last.fail();
    await tester.pump(const Duration(seconds: 1));
    expect(d.editor.notice.value, isNull);
    expect(d.desk.excerpt, isNull);
    expect(d.resultOf(_video), isNotNull);
    expect(d.desk.still, isNull);
    expect(d.excerpts.made, hasLength(2), reason: 'and is not tried again');
  });

  _test('a send does not wait for it', (tester) async {
    for (final stage in _Stage.values) {
      final d = await _at(tester, stage);
      var isSettled = false;
      d.editor.settled.then((_) => isSettled = true).ignore();
      await d.until(tester, () => isSettled);
      expect(d.resultOf(_video), isNotNull);
      if (stage == _Stage.making) {
        expect(d.excerpts.last.isRunning, isTrue, reason: 'not waited for');
      }
    }
  });

  _test('without a maker nothing changes', (tester) async {
    final d = await _choosing(tester, hasExcerpts: false);
    d.tools.selectStep(d.tools.value.quality.steps.first);
    await d.until(tester, () => d.changes.isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(d.desk.excerpt, isNull);
  });

  _test('its picture lies under the original, then over it, and neither '
      'is made anew', (tester) async {
    final d = await _choosing(tester);
    final host = PickerVideoHost(
      d.editor,
      assetOf: (_) => _video,
      policy: EditPolicy.$Android,
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ListenableBuilder(
          listenable: host.changes,
          builder: (context, _) =>
              host.buildPicture(context, GalleryItem(_key)) ??
              const SizedBox.expand(),
        ),
      ),
    );
    List<MediaKey> shown() => [
      for (final view in tester.widgetList<PlayerView>(find.byType(PlayerView)))
        view.lease.key,
    ];
    expect(shown(), isEmpty, reason: 'the viewer has its own');

    d.tools.selectStep(d.tools.value.quality.steps.first);
    await d.until(tester, () => d.excerpts.made.isNotEmpty);
    expect(shown(), isEmpty);
    d.excerpts.last.complete();
    await d.until(tester, () => d.desk.still != null);
    await tester.pump();
    final still = shown().first;
    expect(ExcerptPlayerSources.handles(still), isTrue);
    expect(shown(), [still, _key]);
    await d.until(tester, () => d.desk.still!.isShown);
    await tester.pump();
    expect(shown(), [_key, still]);

    d.excerpts.last.complete();
    await d.until(tester, () => d.desk.excerpt != null);
    await tester.pump();
    final excerpt = shown().first;
    expect(ExcerptPlayerSources.handles(excerpt), isTrue);
    expect(shown(), [excerpt, _key, still]);
    final states = tester
        .stateList<State>(find.byType(PlayerView))
        .take(2)
        .toSet();

    await d.until(tester, () => d.desk.excerpt!.isShown);
    await tester.pump();
    expect(shown(), [_key, excerpt]);
    expect(tester.stateList(find.byType(PlayerView)).toSet(), states);

    d.desk.back();
    await tester.pump();
    expect(shown(), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  test('its player reads its file', () {
    final key = ExcerptPlayerSources.keyOf('/cache/an excerpt.mp4');
    expect(ExcerptPlayerSources.handles(key), isTrue);
    expect(ExcerptPlayerSources.of(key), [
      PlayerSource.local(Uri.file('/cache/an excerpt.mp4')),
    ]);
    expect(ExcerptPlayerSources.handles(_key), isFalse);
    expect(ExcerptPlayerSources.of(_key), isEmpty);
  });
}
