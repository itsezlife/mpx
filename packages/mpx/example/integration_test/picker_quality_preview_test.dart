/// A quality chosen on the picker's page, with the real player and transcoder:
/// the picture is swapped to the excerpt and back on the same frame, standing
/// and playing, and nothing is left behind
/// (`flutter test integration_test/picker_quality_preview_test.dart
/// -d macos --dart-define=CLIP=URL`).
///
/// CLIP is a 16:9 video of 20 s whose frames carry their number: eight squares
/// side by side, from x 1/12 to 11/12 of the width and across the middle, the
/// lowest bit first, white for one. Without it the test is skipped. The app
/// must stay in front: in the background nothing is drawn.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:http_bytes_cache/native_reader.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/native.dart';
import 'package:mpx_ui/mpx_ui.dart';
import 'package:mpx_ui/testing.dart';

const String _clip = String.fromEnvironment('CLIP');

final class _Fetcher implements ContentFetcher {
  _Fetcher(this.files, this.thumbnail) : _edits = EditedFetcher(files);

  final EditFiles files;
  final Uint8List thumbnail;
  final EditedFetcher _edits;

  @override
  Future<FetchedContent> fetch(FetchRequest request) async =>
      EditedFetcher.handles(request.descriptor.key)
      ? _edits.fetch(request)
      : FetchedContent.bytes(thumbnail);

  @override
  bool needsDownload(MediaKey key) => false;
}

/// Counts what is asked of [_excerpts].
final class _Counted implements VideoExcerpts {
  _Counted(this._excerpts);

  final VideoExcerpts _excerpts;
  VideoExcerpt? last;
  int count = 0;

  @override
  VideoExcerpt make(
    String path, {
    required PreparationEdits edits,
    required VideoTrim range,
  }) {
    count++;
    return last = _excerpts.make(path, edits: edits, range: range);
  }
}

/// What the page shows at one moment.
typedef _Seen = ({int number, bool isExcerpt, double position});

/// The picker with the clip on its page.
final class _Page {
  _Page(this.tester);

  final WidgetTester tester;
  final Directory directory = Directory.systemTemp.createTempSync(
    'mpx_quality',
  );
  static const PlatformTranscoder transcoder = PlatformTranscoder();
  final GlobalKey boundary = GlobalKey();
  late final PlayerPool pool;
  late final PickerEditor editor;
  late final SourceVideo source;
  final List<Future<void> Function()> _ends = [];
  late final _Counted made = _Counted(
    CaptureVideoExcerpts(
      transcoder: transcoder,
      outputDirectory: excerpts.path,
    ),
  );

  String get original => '${directory.path}/original.mp4';
  Directory get excerpts => Directory('${directory.path}/excerpts');

  PickerVideoDesk get desk => editor.desk.value!;
  VideoEditController get video => desk.session!.video!;
  bool get isShown => desk.excerpt?.isShown ?? false;

  /// Whether the quality is seen: in one frame, or in the excerpt.
  bool get isSeen => isShown || (desk.still?.isShown ?? false);
  int get filesHeld => excerpts.existsSync() ? excerpts.listSync().length : 0;

  Future<void> open() async {
    final request = await HttpClient().getUrl(Uri.parse(_clip));
    File(original).writeAsBytesSync(
      await consolidateHttpClientResponseBytes(await request.close()),
    );
    final store = await BytesCache.open(directory: '${directory.path}/cache');
    final client = HttpBytesClient();
    final readers = NativeRangedReaders(
      RangedBytes(store: store, client: client),
    );
    pool = PlayerPool(
      backend: NativePlayerBackend(
        readers: readers,
        sourcesOf: (key) => ExcerptPlayerSources.handles(key)
            ? ExcerptPlayerSources.of(key)
            : [PlayerSource.local(Uri.file(original))],
      ),
    );
    source = await transcoder.probe(original);
    final frames = pool.openFrames(const MediaKey.remote('original'));
    final first = (await frames.frameAt(Duration.zero))!;
    final thumbnail = (await first.image.toByteData(
      format: ui.ImageByteFormat.png,
    ))!.buffer.asUint8List();
    first.dispose();
    frames.release();

    final files = EditFiles.directory('${directory.path}/edits');
    final library = FakeMediaLibrary()
      ..insert([
        LibraryAsset(
          id: const LibraryAssetId('clip'),
          kind: LibraryAssetKind.video,
          dimensions: source.dimensions,
          duration: source.duration,
          byteSize: File(original).lengthSync(),
          created: DateTime.utc(2026),
        ),
      ]);
    final pipeline = AssetPipeline(
      fetcher: _Fetcher(files, thumbnail),
      decoders: DecoderRegistry()
        ..register(MediaKind.still, const ImageCodecDecoder()),
    );
    final clock = PlaybackClock(ticks: SchedulerPlaybackTickSource());
    final scope = AssetCacheScope(producer: pipeline, clock: clock);
    final selection = OrderedPickerSelection();
    editor = PickerEditor(
      sourceOf: (_, _) => throw StateError('a photo'),
      videoOf: (asset, _, {required effects}) async {
        final surface = PlayerVideoSurface(
          pool: pool,
          key: PickerCaptureKeys.keyOf(asset),
          effects: effects,
        );
        return PickerEditVideo(
          surface: surface,
          source: source,
          sourceBytes: asset.byteSize,
          path: original,
          players: pool,
          onRelease: surface.release,
        );
      },
      excerpts: made,
      policy: (_) => EditPolicy.$Android,
      files: files,
      encoder: const PlatformPixelEncoder(),
    );
    _ends.add(() async {
      await tester.pumpWidget(const SizedBox());
      editor.dispose();
      await tester.pump(const Duration(milliseconds: 300));
      scope.dispose();
      pipeline.dispose();
      clock.dispose();
      selection.dispose();
      await library.dispose();
      pool.dispose();
      await readers.close();
      await client.close();
      directory.deleteSync(recursive: true);
    });
    await tester.pumpWidget(
      Center(
        child: SizedBox(
          width: 640,
          height: 640,
          child: RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              home: AssetCacheProvider(
                scope: scope,
                child: ViewerPolicyScope(
                  policy: (_) => ViewerPolicy.$Android,
                  child: LibraryPicker(
                    library: library,
                    selection: selection,
                    editor: editor,
                    players: pool,
                    labels: const LibraryGridLabels(
                      photo: 'Photo',
                      video: 'Video',
                      open: 'Open',
                      select: 'Select',
                    ),
                    stateLabels: const LibraryPickerLabels(
                      allMedia: 'Recents',
                      allPhotos: 'All photos',
                      allVideos: 'All videos',
                      cameraAlbum: 'Camera',
                      favourites: 'Favourites',
                      empty: 'Empty',
                      failed: 'Failed',
                      retry: 'Retry',
                      deniedTitle: 'Access',
                      deniedText: 'Allow access.',
                      allowAccess: 'Allow',
                      openSettings: 'Settings',
                      camera: 'Camera',
                      restricted: 'Restricted',
                      limitedText: 'Limited',
                      manage: 'Manage',
                      selectMore: 'More',
                      changeSettings: 'Settings',
                      partialText: 'Partial',
                      cameraDeniedText: 'Camera',
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await wait(1500);
    await tester.tap(find.byType(LibraryGridCell).first);
    await until('the desk', () => editor.desk.value?.isOpen ?? false);
    await wait(1500);
  }

  Future<void> close() async {
    for (final end in _ends) {
      await end();
    }
  }

  Future<void> wait(int milliseconds) =>
      tester.pump(Duration(milliseconds: milliseconds));

  Future<void> until(String what, bool Function() condition) async {
    final clock = Stopwatch()..start();
    while (!condition()) {
      if (clock.elapsed > const Duration(seconds: 20)) {
        final files = excerpts.existsSync() ? excerpts.listSync() : null;
        fail('It never came: $what; $files, ${desk.excerpt}');
      }
      await tester.pump(const Duration(milliseconds: 8));
    }
  }

  Future<ui.Image> shot() =>
      (boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary)
          .toImage();

  /// The number of the frame that shows.
  Future<int> numberOf(ui.Image image) async {
    final box = boundary.currentContext!.findRenderObject()! as RenderBox;
    final view = tester
        .renderObjectList<RenderBox>(find.byType(PlayerView))
        .last;
    final rect = view.localToGlobal(Offset.zero, ancestor: box) & view.size;
    // The picture's box is scaled into the page.
    final corner = view.localToGlobal(
      view.size.bottomRight(Offset.zero),
      ancestor: box,
    );
    final shown = Rect.fromPoints(rect.topLeft, corner);
    final data = (await image.toByteData())!;
    var number = 0;
    for (var bit = 0; bit < 8; bit++) {
      final at =
          shown.topLeft +
          Offset(
            shown.width * (1 / 12 + (bit + 0.5) / 8 * 10 / 12),
            shown.height / 2,
          );
      final offset = (at.dy.round() * image.width + at.dx.round()) * 4;
      final light = data.getUint8(offset + 1);
      expect(light < 80 || light > 175, isTrue, reason: 'bit $bit is $light');
      if (light > 127) number |= 1 << bit;
    }
    return number;
  }

  /// The mean difference of a byte, of 255, over the upper half of the page,
  /// where nothing lies over the picture.
  Future<double> difference(ui.Image a, ui.Image b) async {
    final (one, two) = ((await a.toByteData())!, (await b.toByteData())!);
    final from = a.width * a.height ~/ 5 * 4;
    final to = a.width * a.height ~/ 2 * 4;
    var sum = 0;
    for (var at = from; at < to; at++) {
      sum += (one.getUint8(at) - two.getUint8(at)).abs();
    }
    return sum / (to - from);
  }

  Future<_Seen> look() async {
    final (isExcerpt, position) = (isShown, video.surface.position);
    final image = await shot();
    final number = await numberOf(image);
    image.dispose();
    return (
      number: number,
      isExcerpt: isExcerpt,
      position: position.inMicroseconds / 1e6 * source.frameRate!,
    );
  }

  /// Every picture until [condition] holds.
  Future<List<_Seen>> watch(String what, bool Function() condition) async {
    final seen = [await look()];
    final clock = Stopwatch()..start();
    while (!condition()) {
      if (clock.elapsed > const Duration(seconds: 20)) {
        fail('It never came: $what');
      }
      await tester.pump(const Duration(milliseconds: 8));
      seen.add(await look());
    }
    await tester.pump(const Duration(milliseconds: 8));
    return seen..add(await look());
  }

  void choose(int index) => video.selectStep(video.value.quality.steps[index]);

  int get enginesOfExcerpts =>
      pool.engineCount - (pool.engineCount > 0 ? 1 : 0);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('the picture is swapped on the same frame', (tester) async {
    final page = _Page(tester);
    await page.open();
    addTearDown(page.close);
    final surface = page.video.surface;
    if (surface.state.value.playing) surface.pause();
    expect(page.video.openQuality(), isTrue);
    await page.wait(500);

    // Standing: not one picture is another frame.
    for (final (index, seconds) in const [
      (0, 0.0),
      (1, 3.0),
      (0, 6.51),
      (1, 7.99),
    ]) {
      surface.seekTo(Duration(microseconds: (seconds * 1e6).round()));
      await page.wait(600);
      final before = await page.shot();
      final number = await page.numberOf(before);
      expect(number, (seconds * page.source.frameRate! + 0.001).floor());
      final watch = Stopwatch()..start();
      page.choose(index);
      int? stood;
      final seen = await page.watch('the excerpt', () {
        if (page.isSeen) stood ??= watch.elapsedMilliseconds;
        return page.isShown;
      });
      final took = watch.elapsedMilliseconds;
      expect(seen.map((one) => one.number).toSet(), {number});
      await page.wait(300);
      final after = await page.shot();
      expect(await page.numberOf(after), number);
      final difference = await page.difference(before, after);
      expect(difference, lessThan(8));
      final range = switch (page.desk.excerpt) {
        (final excerpt, isShown: _) => excerpt.state.value,
        null => null,
      };
      debugPrintSynchronously(
        'QUALITY at $seconds s frame $number, seen after $stood ms, the excerpt after $took ms '
        '(${seen.length} pictures), $range, '
        'mean difference ${difference.toStringAsFixed(2)}',
      );
    }
    page.video.closeQuality();
    final back = await page.look();
    expect(back.isExcerpt, isFalse);
    expect(back.number, (7.99 * page.source.frameRate! + 0.001).floor());
    await page.until('no file', () => page.filesHeld == 0);
    expect(page.enginesOfExcerpts, 0);

    // Edited: cropped, turned and with other colours, it lies where the edit
    // showed it.
    final session = page.desk.session!;
    expect(
      page.editor.enter(
        page.desk.asset,
        EditTool.frame,
        page: FakePickerEditPage(),
        policy: EditPolicy.$Android,
      ),
      isTrue,
    );
    EditSurfaceController? tool() => switch (page.editor.state.value) {
      PickerEditState$Open(:final surface) => surface,
      _ => null,
    };
    await page.until(
      'the tool',
      () => tool()?.value.tool != null && tool()!.value.isResting,
    );
    session.crop
      ..turn()
      ..setAngle(EditAngle.degrees(7));
    await page.wait(900);
    tool()!.accept();
    await page.until(
      'the page',
      () => page.editor.state.value is PickerEditState$Idle,
    );
    // The tool played it, and it plays on.
    expect(surface.state.value.playing, isTrue);
    surface.pause();
    await page.wait(700);
    expect(page.video.openQuality(), isTrue);
    await page.wait(500);
    final edited = await page.shot();
    page.choose(0);
    await page.until('the excerpt', () => page.isShown);
    await page.wait(300);
    final difference = await page.difference(edited, await page.shot());
    debugPrintSynchronously(
      'QUALITY edited: mean difference ${difference.toStringAsFixed(2)}',
    );
    expect(difference, lessThan(8));
    page.video.closeQuality();
    session.undo();
    await page.wait(700);

    // Playing it stands at once, and the excerpt that shows is played: round
    // after round of the range, never the original in between.
    surface.seekTo(Duration.zero);
    surface.play();
    await page.wait(300);
    page.video.openQuality();
    expect(surface.state.value.playing, isFalse);
    page.choose(1);
    surface.seekTo(Duration.zero);
    final seen = await page.watch('the excerpt', () => page.isShown);
    expect(surface.state.value.playing, isFalse);
    page.video.togglePlay();
    final shown = Stopwatch()..start();
    var turns = 0;
    var last = surface.position;
    seen.addAll(
      await page.watch('two rounds', () {
        expect(page.isShown, isTrue, reason: 'after ${shown.elapsed}');
        // A little back is only its clock set right.
        if (surface.position < last - const Duration(seconds: 1)) turns++;
        last = surface.position;
        return turns == 2 && last > const Duration(seconds: 1);
      }),
    );
    debugPrintSynchronously(
      'QUALITY playing: $turns turns in ${shown.elapsedMilliseconds} ms',
    );
    page.video.closeQuality();
    await page.until('the original', () => !page.isShown);
    // Two pictures over the turn may be on either side of it.
    final round = 5 * page.source.frameRate!;
    for (final (name, isExcerpt) in [('original', false), ('excerpt', true)]) {
      final gaps = [
        for (final one in seen)
          if (one.isExcerpt == isExcerpt)
            (one.number - one.position + round / 2) % round - round / 2,
      ]..sort();
      debugPrintSynchronously(
        'QUALITY playing, $name: ${gaps.length} pictures, frames from the '
        'playhead ${gaps.first.toStringAsFixed(1)} to '
        '${gaps.last.toStringAsFixed(1)}, the middle '
        '${gaps[gaps.length ~/ 2].toStringAsFixed(1)}',
      );
      expect(gaps.first, greaterThan(-10));
      expect(gaps.last, lessThan(10));
    }
    for (var i = 1; i < seen.length; i++) {
      if (seen[i].isExcerpt == seen[i - 1].isExcerpt) continue;
      // By as much as the playhead went between the two pictures.
      final jump =
          (seen[i].number - seen[i - 1].number) -
          (seen[i].position - seen[i - 1].position);
      debugPrintSynchronously(
        'QUALITY swap ${seen[i - 1]} to ${seen[i]}: '
        '${jump.toStringAsFixed(1)} frames',
      );
      expect(jump.abs(), lessThanOrEqualTo(2));
    }
    expect(surface.state.value.playing, isFalse);
    await page.until('no file', () => page.filesHeld == 0);
    expect(page.enginesOfExcerpts, 0);

    // A send comes while one is made.
    surface.pause();
    page.video.openQuality();
    page.choose(0);
    final count = page.made.count;
    await page.until('its start', () => page.made.count > count);
    final stopped = expectLater(
      page.made.last!.file,
      throwsA(isA<PreparationException>()),
    );
    final output = await _Page.transcoder
        .compress(
          TranscodeRequest(
            sourcePath: page.original,
            outputPath: '${page.directory.path}/sent.mp4',
            preset: CompressionPreset.low,
          ),
        )
        .output;
    expect(output.size, greaterThan(0));
    await stopped;
    await page.until('no file', () => page.filesHeld == 0);
    expect(page.desk.excerpt, isNull);
    expect(page.editor.notice.value, isNull);

    // The page goes while one shows.
    page.choose(1);
    await page.until('the excerpt', () => page.isShown);
    final desk = page.desk;
    page.editor.closeDesk();
    await page.until('the end', () => page.filesHeld == 0);
    await desk.closed;
  }, skip: _clip.isEmpty);

  testWidgets('an editor of its own has it where its picture lies', (
    tester,
  ) async {
    final page = _Page(tester);
    await page.open();
    addTearDown(page.close);
    final asset = page.desk.asset;
    page.editor.closeDesk();
    final result = page.editor.open(
      tester.element(find.byType(LibraryPicker)),
      asset,
    );
    EditSurfaceController? surface() => tester
        .widgetList<EditSurface>(find.byType(EditSurface))
        .firstOrNull
        ?.controller;
    await page.until(
      'the editor',
      () => surface()?.session.value is EditSessionState$Editing,
    );
    final editor = surface()!;
    await page.wait(600);
    expect(editor.enter(EditTool.frame), isTrue);
    await page.wait(600);
    editor.session.crop
      ..turn()
      ..setAngle(EditAngle.degrees(7));
    await page.wait(900);
    editor.accept();
    await page.wait(600);
    expect(editor.enter(EditTool.trim), isTrue);
    await page.wait(600);
    final video = editor.session.video!;
    video.surface
      ..pause()
      ..seekTo(const Duration(seconds: 3));
    expect(video.openQuality(), isTrue);
    await page.wait(900);
    final before = await page.shot();

    bool isShown() =>
        tester.widget<EditCanvas>(find.byType(EditCanvas)).excerpt?.isShown ??
        false;
    video.selectStep(video.value.quality.steps.first);
    await page.until('the excerpt', isShown);
    await page.wait(300);
    final difference = await page.difference(before, await page.shot());
    debugPrintSynchronously(
      'QUALITY alone: mean difference ${difference.toStringAsFixed(2)}',
    );
    expect(difference, lessThan(8));

    video.closeQuality();
    await page.until('no file', () => page.filesHeld == 0);
    expect(isShown(), isFalse);
    editor.session.cancelTool();
    expect(editor.session.done(), isTrue);
    expect((await result)!.recipe.geometry, isNotNull);
    await page.wait(500);
  }, skip: _clip.isEmpty);
}
