/// One whole edit of a video on the picker's page, with the real player and
/// transcoder: cut, mute, crop and turn, a stroke, a sticker, a cover, the
/// quality and the export. The frames of the file that is made are held to
/// what the page showed at the same times
/// (`flutter test integration_test/picker_video_edit_test.dart -d macos`).
///
/// `--dart-define=CLIP=URL` edits another clip: the bundled one is too small for
/// a choice of quality and too short for a cover. With
/// `--dart-define=KEEP=true` the pictures and the video stay in the directory
/// the log names. The app must stay in front: in the background nothing is
/// drawn.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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

const String _clip = String.fromEnvironment('CLIP');
const bool _keep = bool.fromEnvironment('KEEP');

/// The original as the library has it, and the file that was made.
const MediaKey _made = MediaKey.remote('made');

final class _Media {
  _Media(this.directory);

  final Directory directory;
  late final IBytesStore store;
  late final HttpBytesClient client;
  late final NativeRangedReaders readers;
  late final PlayerPool pool;

  String get original => '${directory.path}/original.mp4';
  String get made => '${directory.path}/made.mp4';
  String get edits => '${directory.path}/edits';

  Future<void> open() async {
    final Uint8List bytes;
    if (_clip.isEmpty) {
      final data = await rootBundle.load('assets/media/clip.mp4');
      bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } else {
      final request = await HttpClient().getUrl(Uri.parse(_clip));
      final response = await request.close();
      bytes = await consolidateHttpClientResponseBytes(response);
    }
    File(original).writeAsBytesSync(bytes);
    store = await BytesCache.open(directory: '${directory.path}/cache');
    client = HttpBytesClient();
    readers = NativeRangedReaders(RangedBytes(store: store, client: client));
    pool = PlayerPool(
      backend: NativePlayerBackend(
        readers: readers,
        sourcesOf: (key) => [
          PlayerSource.local(Uri.file(key == _made ? made : original)),
        ],
      ),
    );
  }

  Future<void> close() async {
    pool.dispose();
    await readers.close();
    await client.close();
    if (!_keep) directory.deleteSync(recursive: true);
  }

  Future<void> save(String name, ui.Image image) async {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File(
      '${directory.path}/$name.png',
    ).writeAsBytesSync(data!.buffer.asUint8List());
  }
}

/// The first frame of the clip, as the platform's library would give it.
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

/// The mean difference of a byte, of 255, away from the edges.
Future<double> _difference(ui.Image a, ui.Image b) async {
  expect((a.width, a.height), (b.width, b.height));
  final one = (await a.toByteData())!;
  final two = (await b.toByteData())!;
  var sum = 0;
  var count = 0;
  for (var y = 4; y < a.height - 4; y++) {
    for (var x = 4; x < a.width - 4; x++) {
      final at = (y * a.width + x) * 4;
      for (var channel = 0; channel < 3; channel++) {
        sum += (one.getUint8(at + channel) - two.getUint8(at + channel)).abs();
        count++;
      }
    }
  }
  return sum / count;
}

Future<ui.Image> _scaled(ui.Image image, int width, int height) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..filterQuality = FilterQuality.medium,
  );
  return recorder.endRecording().toImage(width, height);
}

Future<ui.Image> _sticker() {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawCircle(
      const Offset(128, 128),
      110,
      Paint()..color = const Color(0xFF7E57C2),
    )
    ..drawRect(
      const Rect.fromLTWH(118, 40, 90, 60),
      Paint()..color = const Color(0xFFFFFFFF),
    );
  return recorder.endRecording().toImage(256, 256);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  for (final width in const [390.0, 320.0]) {
    testWidgets('the file has what the page showed, ${width.round()} wide', (
      tester,
    ) async {
      final media = _Media(
        Directory.systemTemp.createTempSync('mpx_video_round'),
      );
      debugPrintSynchronously('ROUND ${media.directory.path}');
      await media.open();
      addTearDown(media.close);
      const transcoder = PlatformTranscoder();
      final source = await transcoder.probe(media.original);
      final frames = media.pool.openFrames(const MediaKey.remote('original'));
      final first = (await frames.frameAt(Duration.zero))!;
      final thumbnail = (await first.image.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
      first.dispose();
      frames.release();

      final files = EditFiles.directory(media.edits);
      final library = FakeMediaLibrary()
        ..insert([
          LibraryAsset(
            id: const LibraryAssetId('clip'),
            kind: LibraryAssetKind.video,
            dimensions: source.dimensions,
            duration: source.duration,
            byteSize: File(media.original).lengthSync(),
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
      final editor = PickerEditor(
        sourceOf: (_, _) => throw StateError('a photo'),
        videoOf: (asset, _, {required effects}) async {
          final surface = PlayerVideoSurface(
            pool: media.pool,
            key: PickerCaptureKeys.keyOf(asset),
            effects: effects,
          );
          return PickerEditVideo(
            surface: surface,
            source: await transcoder.probe(media.original),
            sourceBytes: asset.byteSize,
            onRelease: surface.release,
          );
        },
        // A phone has all the tools; a computer's own set is smaller.
        policy: (_) => EditPolicy.$Android,
        files: files,
        encoder: const PlatformPixelEncoder(),
        entityPicture: (_, _) async => HostPicture.still(await _sticker()),
        slots: EditSlots(
          pickEntity: (_) async => EntityPick.host(
            content: const HostContentKey('dot'),
            size: SourceSize(256, 256),
          ),
        ),
      );

      final boundary = GlobalKey();
      await tester.pumpWidget(
        Center(
          child: SizedBox(
            width: width,
            height: 580,
            child: RepaintBoundary(
              key: boundary,
              child: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 580),
                  devicePixelRatio: tester.view.devicePixelRatio,
                  padding: const EdgeInsets.only(top: 24, bottom: 20),
                  viewPadding: const EdgeInsets.only(top: 24, bottom: 20),
                ),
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
                        players: media.pool,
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
        ),
      );

      Future<void> wait([int milliseconds = 700]) =>
          tester.pump(Duration(milliseconds: milliseconds));
      Future<void> until(String what, bool Function() condition) async {
        final clock = Stopwatch()..start();
        while (!condition()) {
          if (clock.elapsed > const Duration(seconds: 20)) {
            fail('It never came: $what; ${editor.state.value}');
          }
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      Future<ui.Image> screen([double ratio = 2]) =>
          (boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: ratio);
      var shots = 0;
      Future<void> look(String name) async =>
          media.save('${'${shots++}'.padLeft(2, '0')}_$name', await screen(3));
      EditSurfaceController surface() => switch (editor.state.value) {
        PickerEditState$Open(:final surface) => surface,
        final state => fail('no tool: $state'),
      };
      Finder press(String label) => find
          .byWidgetPredicate(
            (widget) => widget is EditorPress && widget.label == label,
          )
          .hitTestable();
      Future<void> goInto(String word) async {
        await tester.tap(press(word).first);
        await until(
          word,
          () => switch (editor.state.value) {
            PickerEditState$Open(:final surface) =>
              surface.value.tool != null && surface.value.isResting,
            _ => false,
          },
        );
        await wait(300);
      }

      Future<void> done() async {
        surface().accept();
        await until(
          'the page',
          () => editor.state.value is PickerEditState$Idle,
        );
        await wait();
      }

      await wait(1500);
      await tester.tap(find.byType(LibraryGridCell).first);
      await until('the desk', () => editor.desk.value?.isOpen ?? false);
      final desk = editor.desk.value!;
      final session = desk.session!;
      final video = session.video!;
      await wait(1500);
      await look('open');

      // Playing, through a tool and out again: it never stands still.
      final player = media.pool.lease(desk.key);
      await tester.tap(find.byKey(const ValueKey('mpx-viewer-play')));
      await until('playback', () => player.state.value.playing);
      await wait();
      await look('playing');
      final before = player.position;
      await goInto('Crop');
      session.crop.turn();
      await wait(600);
      session.crop.turn();
      await wait(600);
      await look('crop');
      expect(player.state.value.playing, isTrue);
      expect(player.position, isNot(before));
      await done();
      await look('cropped');
      expect(player.state.value.playing, isTrue, reason: 'handed back');

      // Paused by the user, it plays in a tool, and on after it.
      player.pause();
      await until('the pause', () => !player.state.value.playing);
      await goInto('Crop');
      await until('playback in a tool', () => player.state.value.playing);
      session.crop.turn();
      await wait(600);
      session.crop.setAngle(EditAngle.degrees(5));
      await wait(900);
      // A corner pulled in, by the finger.
      final corner = await tester.startGesture(
        tester.getTopLeft(find.byType(EditCanvas).last) +
            session.crop.scene.value!.frame.bottomRight,
      );
      await corner.moveBy(const Offset(-20, -20));
      await corner.moveBy(const Offset(-30, -70));
      await corner.up();
      await wait(1500);
      await look('cut');
      await done();
      final cut = session.recipe.value!.geometry!;
      expect(cut.angle, EditAngle.degrees(5));
      expect(cut.size.height, lessThan(source.dimensions.height * 0.95));

      await goInto('Draw');
      final canvas = tester.getRect(find.byType(EditCanvas).last);
      final pen = await tester.startGesture(
        canvas.center + const Offset(-50, -70),
      );
      for (var i = 0; i < 12; i++) {
        await pen.moveBy(Offset(8, i.isEven ? 11 : -3));
        await wait(16);
      }
      await pen.up();
      await wait(300);
      await look('draw');
      await done();
      expect(session.recipe.value!.paint?.items, hasLength(1));

      await goInto('Draw');
      await tester.tap(press('Stickers').first);
      await until(
        'the sticker',
        () => session.recipe.value!.entities?.entities.length == 1,
      );
      await wait(600);
      await look('sticker');
      await done();

      // The controls, by the finger where a finger moves them.
      final controls = tester.getRect(find.byType(EditorVideoControls));
      Offset at(Duration time, double out) =>
          controls.topLeft + Offset(video.xOf(time)! + out, 65);
      final total = source.duration;
      final start = await tester.startGesture(at(Duration.zero, -5));
      await start.moveBy(Offset(controls.width * 0.2, 0));
      await wait();
      await look('trim');
      await start.up();
      final end = await tester.startGesture(at(total, 5));
      await end.moveBy(Offset(-controls.width * 0.3, 0));
      await wait(300);
      await end.up();
      await wait();
      final kept = video.value.range;
      final length = kept.end - kept.start;
      expect(kept.start, greaterThan(Duration.zero));
      expect(kept.end, lessThan(total));

      final hasQuality = video.openQuality();
      if (hasQuality) {
        await wait();
        await look('quality');
        video
          ..selectStep(
            video.value.quality.steps[video.value.quality.steps.length - 2],
          )
          ..closeQuality();
        await wait();
      }

      if (video.value.canCover) {
        await tester.tap(press('Cover').first);
        await wait();
        final cover = await tester.startGesture(
          controls.topLeft + const Offset(22, 65),
        );
        await cover.moveTo(
          controls.topLeft + Offset(controls.width / 2 + 30, 65),
        );
        await wait();
        await cover.up();
        await look('cover');
        await tester.tap(press('Set cover').first);
        await wait();
        expect(video.value.part?.cover, isNotNull);
      }

      await tester.tap(press('Mute').first);
      await wait();
      expect(video.value.isMuted, isTrue);
      await look('muted');

      // What the page shows at a few times, under its bars.
      player.pause();
      await wait(400);
      final viewer = tester
          .widget<MediaViewer>(find.byType(MediaViewer))
          .controller!;
      expect(viewer.isHeld, isFalse);
      final box = tester.getRect(find.byType(EditorVideoControls));
      expect(box.width, width);
      final seen = <Duration, ui.Image>{};
      final frame = Duration(microseconds: (1e6 / source.frameRate!).round());
      final size = desk.size!;
      for (final share in const [0.0, 0.35, 0.8]) {
        final time = _onFrame(
          kept.start + length * share,
          frame,
          after: share == 0,
        );
        video.moveHandle(VideoHandle.play, time);
        await until(
          'the frame at $time',
          () => (video.surface.position - time).abs() < frame,
        );
        await wait();
        await look('at_${time.inMilliseconds}');
        final page = tester.renderObject<RenderRepaintBoundary>(
          find
              .descendant(
                of: find.byType(PickerDeskPicture),
                matching: find.byType(RepaintBoundary),
              )
              .first,
        );
        expect(
          page.size.aspectRatio,
          closeTo(size.aspectRatio, 0.01),
          reason: 'the picture alone',
        );
        seen[time] = await page.toImage(pixelRatio: 3);
      }

      await until('the files', () => !desk.isUnsaved);
      final told = desk.output;
      await look('done');
      await tester.binding.handlePopRoute();
      await wait(1500);
      expect(find.byType(MediaViewer), findsNothing);
      await look('grid');
      expect(player.state.value.playing, isFalse);
      player.release();

      final result = editor.results.value.values.single;
      expect(result.overlay, isNotNull);
      final watch = Stopwatch()..start();
      final output = await transcoder
          .compress(
            TranscodeRequest(
              sourcePath: media.original,
              outputPath: media.made,
              preset: null,
              edits: PreparationEdits(
                recipe: result.recipe,
                settings: result.settings,
                overlay: result.overlay,
                directory: media.edits,
              ),
            ),
          )
          .output;
      final made = await transcoder.probe(media.made);
      debugPrintSynchronously(
        'ROUND made $made in ${watch.elapsedMilliseconds} ms, '
        '${File(media.made).lengthSync()} bytes, told $told',
      );
      expect(made.hasAudio, isFalse);
      expect(made.dimensions, output.dimensions);
      expect(
        made.dimensions.width / made.dimensions.height,
        closeTo(size.aspectRatio, 0.02),
      );
      expect(
        (made.duration - length).inMilliseconds.abs(),
        lessThanOrEqualTo(2 * frame.inMilliseconds),
      );

      final MediaDimensions(width: across, height: down) = made.dimensions;
      final reader = media.pool.openFrames(_made);
      for (final MapEntry(key: time, value: shot) in seen.entries) {
        final shown = await _scaled(shot, across, down);
        final all = <(double, int)>[];
        for (var step = -2; step <= 2; step++) {
          final at = time - kept.start + frame * step + frame * 0.5;
          if (at.isNegative) continue;
          final taken = (await reader.frameAt(at))!;
          final image = await _scaled(taken.image, across, down);
          taken.dispose();
          all.add((await _difference(shown, image), step));
          if (step == 0) {
            await media.save('page_${time.inMilliseconds}', shown);
            await media.save('file_${time.inMilliseconds}', image);
          }
        }
        all.sort((a, b) => a.$1.compareTo(b.$1));
        debugPrintSynchronously(
          'ROUND $time: mean ${all.first.$1.toStringAsFixed(2)} of 255 at '
          'frame ${all.first.$2}; the next ${all[1].$1.toStringAsFixed(2)}',
        );
        expect(all.first.$2.abs(), lessThanOrEqualTo(1), reason: '$time');
        // The encoder costs the small bundled clip more.
        expect(all.first.$1, lessThan(_clip.isEmpty ? 10 : 6), reason: '$time');
      }
      reader.release();

      await tester.pumpWidget(const SizedBox());
      editor.dispose();
      scope.dispose();
      pipeline.dispose();
      clock.dispose();
      selection.dispose();
      await library.dispose();
    });
  }
}

/// A time inside of a frame, where every reader finds the same one.
Duration _onFrame(Duration time, Duration frame, {required bool after}) {
  final number = time.inMicroseconds / frame.inMicroseconds;
  return frame * ((after ? number.ceil() : number.floor()) + 0.5);
}
