import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:http_bytes_cache/native_reader.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/native.dart';
import 'package:mpx_ui/mpx_ui.dart';

/// Colour and curves on a video from the picker to the exported file: the
/// tools as the package offers them, the paused preview over the platform's
/// player, and the same frame of the platform's export beside it.
///
/// The app must stay in front: in the background nothing is drawn.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const size = MediaDimensions(320, 180);
  final asset = FakeMediaLibrary.assetAt(3);
  final key = PickerCaptureKeys.keyOf(asset);
  const exported = MediaKey.remote('exported');

  late Directory temp;
  late IBytesStore store;
  late NativePlayerBackend backend;
  final paths = <MediaKey, String>{};

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('mpx_picked_colour_');
    final data = await rootBundle.load('assets/tones.mp4');
    paths[key] = '${temp.path}/tones.mp4';
    File(paths[key]!).writeAsBytesSync(data.buffer.asUint8List());
    store = await BytesCache.open(
      directory: '${temp.path}/cache',
      throwOnOpenFailure: true,
    );
    backend = NativePlayerBackend(
      readers: NativeRangedReaders(
        RangedBytes(store: store, client: HttpBytesClient()),
      ),
      sourcesOf: (key) => [PlayerSource.local(Uri.file(paths[key]!))],
    );
  });
  tearDownAll(() async {
    await store.close();
    temp.deleteSync(recursive: true);
  });

  Future<PixelImage> frameOf(MediaKey key, Duration at) async {
    final reader = backend.openFrames(key);
    try {
      final frame = (await reader.frameAt(at))!;
      try {
        return await PixelImage.read(frame.image);
      } finally {
        frame.dispose();
      }
    } finally {
      reader.release();
    }
  }

  // Off by default on desktops, where a host turns the colours on.
  for (final (name, policy) in [
    ('phone', EditPolicy.$IOS),
    (
      'desktop',
      EditPolicy.forEnvironment(
        const EditEnvironment(
          platform: EditPlatform.macOS,
          width: EditWidthClass.wide,
          input: EditInputClass.pointer,
        ),
      ).copyWith(turnedOn: const {EditTool.adjust}),
    ),
  ]) {
    testWidgets('the export of a picked video has the colours of its preview: '
        '$name', (tester) async {
      final pool = PlayerPool(backend: backend);
      PlayerVideoSurface? opened;
      final editor = PickerEditor(
        sourceOf: (_, _) => throw StateError('No photo here'),
        videoOf: (asset, _, {required effects}) async {
          expectSync(effects, isTrue, reason: 'the player draws them');
          final surface = opened = PlayerVideoSurface(
            pool: pool,
            key: key,
            effects: effects,
          )..setMuted(muted: true);
          return PickerEditVideo(
            surface: surface,
            source: const SourceVideo(
              dimensions: size,
              duration: Duration(seconds: 3),
              codec: SourceCodec.h264,
              videoBitrate: 1000000,
              frameRate: 25,
              hasAudio: false,
            ),
            sourceBytes: File(paths[key]!).lengthSync(),
            path: paths[key]!,
            players: pool,
            onRelease: surface.release,
          );
        },
        files: EditFiles.directory('${temp.path}/edits_$name'),
        encoder: const PlatformPixelEncoder(),
      );
      addTearDown(pool.dispose);
      addTearDown(editor.dispose);

      Future<void> until(bool Function() condition) async {
        for (var i = 0; !condition(); i++) {
          if (i > 400) {
            fail(
              'It never came: ${editor.state.value}, '
              '${editor.notice.value}, ${opened?.state.value}',
            );
          }
          await tester.pump(const Duration(milliseconds: 16));
          if (editor.state.value case PickerEditState$Open(:final surface)) {
            surface.advance(const Duration(milliseconds: 50));
          }
        }
      }

      editor.show(asset, policy: policy);
      await until(() => opened != null);
      // As on the picker's page: a player is there for its picture.
      await tester.pumpWidget(Builder(builder: opened!.buildPicture));
      await until(() => editor.desk.value?.isOpen ?? false);
      expect(
        editor.enter(asset, EditTool.adjust, page: _Page(), policy: policy),
        isTrue,
      );
      await until(() {
        final state = editor.state.value;
        return state is PickerEditState$Open &&
            state.surface.value.tool != null &&
            state.surface.value.isResting;
      });
      final surface = (editor.state.value as PickerEditState$Open).surface;
      final session = surface.session;
      final preview = session.preview! as EditPreview$Video;

      final boundary = GlobalKey();
      final canvas = EditCanvasController(frame: preview.frame);
      addTearDown(canvas.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: boundary,
              child: SizedBox(
                width: size.width.toDouble(),
                height: size.height.toDouble(),
                child: EditCanvas(controller: canvas, preview: preview),
              ),
            ),
          ),
        ),
      );
      // The middle of frame 30.
      const at = Duration(milliseconds: 1220);
      session.adjust
        ..setValue(AdjustTool.contrast, 0.6)
        ..setValue(AdjustTool.warmth, 0.5);
      if (policy
          .toolsFor(EditScenario.attach, EditSourceKind.video)
          .contains(EditTool.curves)) {
        session.adjust
          ..open(AdjustSection.curves)
          ..setLevel(ToneLevel.shadows, 0.4);
      }
      final adjust = session.recipe.value!.adjust!;
      expect(adjust.curves != ToneCurves.linear, name == 'phone');
      final player = editor.desk.value!.session!;
      expect(identical(player, session), isTrue, reason: "the desk's session");
      (session.item as EditItem$Video).surface
        ..pause()
        ..seekTo(at);
      await until(() => preview.covers);
      await tester.pump(const Duration(milliseconds: 300));
      final object =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final picture = await object.toImage();
      final shown = await PixelImage.read(picture);
      picture.dispose();

      expect(surface.accept(), isTrue);
      await until(() => editor.state.value is PickerEditState$Idle);
      await editor.settled;
      final result = editor.results.value[key]!;
      expect(result.recipe.adjust, adjust);

      final output = await const PlatformTranscoder()
          .compress(
            TranscodeRequest(
              sourcePath: paths[key]!,
              outputPath: '${temp.path}/$name.mp4',
              preset: null,
              edits: PreparationEdits(
                recipe: result.recipe,
                settings: result.settings,
                overlay: result.overlay,
                directory: '${temp.path}/edits_$name',
              ),
            ),
          )
          .output;
      expect(output.reencoded, isTrue);
      paths[exported] = output.path;
      final sent = await frameOf(exported, at);
      final untouched = await frameOf(key, at);

      final apart = VideoToneParity.difference(sent, shown);
      final changed = VideoToneParity.difference(sent, untouched);
      debugPrint('PICKED_COLOUR $name: $apart apart, $changed changed');
      expect(apart, lessThanOrEqualTo(VideoToneParity.tolerance));
      expect(changed, greaterThan(10));
    });
  }
}

/// The picker's page, which shows nothing here.
final class _Page implements PickerEditPage {
  @override
  bool hold(VoidCallback onBack) => true;

  @override
  void release() {}

  @override
  Future<void> whenAtRest() async {}

  @override
  Future<void> prepare(MediaKey key, EditedPicture? picture) async {}
}
