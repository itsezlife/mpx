import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player_example/local_media.dart';
import 'package:mpx_ui/mpx_ui.dart';

/// A video under edit on the platform's own player, across every pause and
/// play: the picture is taken frame by frame, and each one is held to the
/// frame it names and to the colours that were set.
///
/// The app must stay in front: in the background nothing is drawn.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late LocalMedia media;

  setUpAll(() async => media = await LocalMedia.start());
  tearDownAll(() => media.close());

  final colours = [
    for (final name in ['contrast 0.8', 'warmth 0.8', 'curves of the channels'])
      VideoToneParity.cases[name]!,
  ];

  for (final (name, key) in [
    ('plain', LocalMedia.named),
    ('turned', LocalMedia.namedTurned),
    ('HDR', LocalMedia.namedHdr),
  ]) {
    group(name, () {
      late _Watch watch;

      Future<bool> open(WidgetTester tester) async {
        if (media.backend.effects == AdjustSupport.none) {
          markTestSkipped('the player has no effect chain here');
          return false;
        }
        final pool = PlayerPool(backend: media.backend);
        addTearDown(pool.dispose);
        watch = _Watch(
          tester,
          PlayerVideoSurface(pool: pool, key: key, effects: true),
        );
        await watch.mount();
        return true;
      }

      testWidgets('pause and play with colours changed', (tester) async {
        if (!await open(tester)) return;
        watch.adjust(colours[0]);
        for (var round = 0; round < 4; round++) {
          watch.play();
          await watch.take(300 + round * 37);
          watch.pause();
          await watch.take(400);
          expect(watch.isCovered, isTrue, reason: 'round $round');
        }
        await watch.expectNoJump('$name, pause and play');
      });

      testWidgets('colours changed while paused, then play', (tester) async {
        if (!await open(tester)) return;
        watch.adjust(colours[0]);
        await watch.take(300);
        for (var round = 0; round < 6; round++) {
          for (var value = 1; value <= 5; value++) {
            watch.adjust(
              AdjustPart(
                values: {
                  AdjustTool.exposure: (round.isEven ? 1 : -1) * value / 7,
                },
              ),
            );
            await watch.take(20);
          }
          // The tap may come long after the slider, or at once.
          if (round.isOdd) await watch.take(300);
          watch.play();
          await watch.take(330);
          watch.pause();
          await watch.take(300);
        }
        await watch.expectNoJump('$name, changed while paused');
      });

      testWidgets('seeks while paused', (tester) async {
        if (!await open(tester)) return;
        watch.adjust(colours[1]);
        await watch.take(300);
        for (final (index, number) in [40, 41, 12, 80, 13, 0, 89].indexed) {
          watch
            ..adjust(colours[index % 3])
            ..seek(number);
          await watch.take(350);
          expect(watch.taken.last.number, number, reason: 'the frame sought');
          expect(watch.isCovered, isTrue, reason: 'frame $number');
        }
        // A finger on a handle: seeks faster than they are answered.
        for (var number = 20; number < 60; number += 2) {
          watch.seek(number);
          await watch.take(16);
        }
        await watch.take(400);
        expect(watch.taken.last.number, 58);
        watch.play();
        await watch.take(300);
        await watch.expectNoJump('$name, seeks', isSought: true);
      });

      testWidgets('quick taps', (tester) async {
        if (!await open(tester)) return;
        watch.adjust(colours[2]);
        await watch.take(300);
        for (var tap = 0; tap < 24; tap++) {
          tap.isEven ? watch.play() : watch.pause();
          if (tap % 5 == 0) watch.adjust(colours[tap % 3]);
          await watch.take(const [10, 40, 90, 20, 150][tap % 5]);
        }
        await watch.take(400);
        expect(watch.isCovered, isTrue);
        await watch.expectNoJump('$name, quick taps', isTapped: true);
      });

      testWidgets('a video nobody changed is never covered', (tester) async {
        if (!await open(tester)) return;
        await watch.take(300);
        watch.play();
        await watch.take(300);
        watch.pause();
        await watch.take(300);
        expect(watch.isCovered, isFalse);
        await watch.expectNoJump('$name, untouched');
      });
    });
  }

  // Frames are read ahead while the player runs, and a seek to the one that
  // reading stopped at used to end only with the next play or seek. Which frame
  // that is belongs to the clip and the place, so all about there are tried.
  testWidgets('a seek after playing always gets its frame', (tester) async {
    if (media.backend.effects == AdjustSupport.none) {
      markTestSkipped('the player has no effect chain here');
      return;
    }
    final pool = PlayerPool(backend: media.backend);
    addTearDown(pool.dispose);
    final watch = _Watch(
      tester,
      PlayerVideoSurface(pool: pool, key: LocalMedia.named, effects: true),
    );
    await watch.mount();
    final late = <int>[];
    for (var number = 45; number <= 65; number++) {
      watch.seek(9);
      expect(await watch.isOn(9), isTrue, reason: 'before $number');
      watch.play();
      await tester.pump(const Duration(milliseconds: 250));
      watch
        ..pause()
        ..seek(number);
      if (!await watch.isOn(number)) late.add(number);
    }
    expect(late, isEmpty);
  });
}

/// One picture as it was on the screen.
final class _Taken {
  _Taken(this.at, this.number, this.pixels, this.adjust, this.note);

  /// When, in milliseconds.
  final int at;

  /// The frame it names; null for one that cannot be read.
  final int? number;
  final PixelImage pixels;

  /// The colours that were set.
  final AdjustPart? adjust;
  final String note;
}

/// The editor's canvas over a surface, pixel for pixel, and what it showed.
final class _Watch {
  _Watch(this._tester, this.surface);

  static const _size = Size(320, 180);

  final WidgetTester _tester;
  final PlayerVideoSurface surface;
  final GlobalKey _boundary = GlobalKey();
  final Stopwatch _clock = Stopwatch()..start();
  late final EditPreview$Video preview;
  final List<_Taken> taken = [];
  String _note = '';

  Future<void> mount() async {
    surface.setMuted(muted: true);
    addTearDown(surface.release);
    preview =
        EditPreview.video(
              surface,
              recipe: EditRecipe(
                source: const RecipeSource(
                  MediaDimensions(320, 180),
                  duration: Duration(seconds: 3),
                ),
              ),
              maxSide: 2560,
            )
            as EditPreview$Video;
    addTearDown(preview.dispose);
    final canvas = EditCanvasController(frame: preview.frame);
    addTearDown(canvas.dispose);
    await _tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: RepaintBoundary(
            key: _boundary,
            child: SizedBox.fromSize(
              size: _size,
              child: EditCanvas(controller: canvas, preview: preview),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 100 && surface.standingAt.value == null; i++) {
      await _tester.pump(const Duration(milliseconds: 50));
    }
    expect(surface.standingAt.value, Duration.zero);
    await _tester.pump(const Duration(milliseconds: 200));
  }

  bool get isCovered => preview.covers;

  void play() {
    surface.play();
    _note = 'play';
  }

  void pause() {
    surface.pause();
    _note = 'pause';
  }

  void seek(int number) {
    surface.seekTo(Duration(microseconds: number * 1000000 ~/ 30 + 10000));
    _note = 'seek $number';
  }

  /// Whether the player stands on frame [number] within a second.
  Future<bool> isOn(int number) async {
    final until = _clock.elapsedMilliseconds + 1000;
    while (_clock.elapsedMilliseconds < until) {
      await _tester.pump(const Duration(milliseconds: 5));
      final at = surface.standingAt.value;
      if (at != null && (at.inMicroseconds * 30 / 1000000).round() == number) {
        return true;
      }
    }
    return false;
  }

  void adjust(AdjustPart? adjust) {
    preview.recipe = preview.recipe.withAdjust(adjust);
    _note = '$_note adjust';
  }

  /// Takes every picture of the next [milliseconds].
  Future<void> take(int milliseconds) async {
    final until = _clock.elapsedMilliseconds + milliseconds;
    do {
      await _tester.pump();
      final object =
          _boundary.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final at = _clock.elapsedMilliseconds;
      final note =
          '${preview.covers ? 'F' : 'p'} '
          '${surface.standingAt.value?.inMilliseconds ?? '-'} $_note';
      final adjust = preview.recipe.adjust;
      final image = await object.toImage();
      final pixels = await PixelImage.read(image);
      image.dispose();
      taken.add(_Taken(at, _numberIn(pixels), pixels, adjust, note));
      _note = '';
    } while (_clock.elapsedMilliseconds < until);
  }

  // The fields: white, black, seven bits, their parity.
  static int? _numberIn(PixelImage pixels) {
    int fieldAt(int index) =>
        pixels.rgba[(162 * 320 + index * 32 + 16) * 4 + 1];
    final (white, black) = (fieldAt(0), fieldAt(1));
    if (white - black < 40) return null;
    final middle = (white + black) / 2;
    var (number, ones) = (0, 0);
    for (var bit = 0; bit < 7; bit++) {
      if (fieldAt(bit + 2) > middle) {
        number |= 1 << bit;
        ones++;
      }
    }
    return (fieldAt(9) > middle) == ones.isOdd ? number : null;
  }

  /// No picture is of an earlier frame than the one before it, but for the
  /// turn of the loop and, when [isSought], a seek; and each has the colours
  /// set, over the frame it names.
  Future<void> expectNoJump(
    String name, {
    bool isSought = false,
    bool isTapped = false,
  }) async {
    final frames = <int, PixelImage>{};
    final expected = <(int, AdjustPart?), PixelImage>{};
    var (worst, sum) = (0.0, 0.0);
    AdjustPart? older;
    var (startedAt, start) = (-1, 0);
    var (isSeen, changedAt, lag, late) = (true, 0, 0, 0);
    final wrong = <String>[];
    final log = <String>[];
    for (final (index, shot) in taken.indexed) {
      final number = shot.number;
      if (number == null) {
        wrong.add('$index: names no frame');
        log.add('$index ${shot.at} ? ${shot.note}');
        continue;
      }
      final frame = frames[number] ??= await _frame(number);
      double from(AdjustPart? adjust) => VideoToneParity.difference(
        shot.pixels,
        expected[(number, adjust)] ??= VideoToneParity.expected(frame, adjust),
      );
      final isNewer = index > 0 && taken[index - 1].adjust != shot.adjust;
      if (isNewer) {
        // Changed again before the last value was seen: that one is skipped.
        if (isSeen) older = taken[index - 1].adjust;
        isSeen = false;
        changedAt = shot.at;
      }
      var difference = from(shot.adjust);
      if (difference <= VideoToneParity.tolerance) {
        if (!isSeen && shot.at - changedAt > lag) lag = shot.at - changedAt;
        isSeen = true;
      } else if (!isSeen && from(older) <= VideoToneParity.tolerance) {
        // Late with a change made at this moment, which is no jump; the new
        // colours followed by the old ones would be.
        difference = 0;
        late++;
      } else {
        wrong.add('$index: ${difference.toStringAsFixed(2)} off');
      }
      final previous = index == 0 ? null : taken[index - 1].number;
      if (shot.note.contains('play')) startedAt = shot.at;
      if (shot.note.contains('pause')) startedAt = -1;
      if (startedAt >= 0 && number != previous) {
        if (shot.at - startedAt > start) start = shot.at - startedAt;
        startedAt = -1;
      }
      if (difference > worst) worst = difference;
      sum += difference;
      final isBack =
          previous != null && number < previous && previous - number < 60;
      if (isBack && !isSought) wrong.add('$index: from $previous to $number');
      log.add(
        '$index ${shot.at} #$number ${difference.toStringAsFixed(2)} '
        '${shot.note}',
      );
    }
    debugPrint(
      'PAUSED_FRAME $name: ${taken.length} pictures, colours off by '
      '${(sum / taken.length).toStringAsFixed(2)} in the mean, '
      '${worst.toStringAsFixed(2)} at worst; $late late with a change, by '
      '$lag ms at most; $start ms from a play to its first other frame; '
      '${wrong.length} wrong',
    );
    if (wrong.isNotEmpty) log.forEach(debugPrint);
    // A slider over a paused video answers in the picture of its move.
    if (!isTapped) expect(late, 0);
    expect(wrong, isEmpty);
  }

  Future<PixelImage> _frame(int number) async {
    final frame = (await surface.frames.frameAt(
      Duration(microseconds: number * 1000000 ~/ 30 + 10000),
    ))!;
    final pixels = await PixelImage.read(frame.image);
    frame.dispose();
    return pixels;
  }
}
