/// A sticker that moves, and an emoji that does in a text, over a photo and
/// over a video: played in the whole
/// editor at the width of a phone, exported, and the frames of the export held
/// to the editor's. The Lottie renderer, the player and the transcoder are the
/// real ones (`flutter test integration_test/moving_sticker_test.dart -d macos`).
///
/// With `--dart-define=FRAMES=DIR` what was shown and made is also written
/// there; on macOS `DIR` must be one the app's sandbox lets it write to.
/// `--dart-define=STICKER=assets/media/NAME` takes another of the app's files.
library;

import 'dart:io';
import 'dart:math' as math;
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
import 'package:mpx_example/emoji_panel.dart';
import 'package:mpx_example/moving_stickers.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/native.dart';
import 'package:mpx_ui/mpx_ui.dart';

const String _framesDirectory = String.fromEnvironment('FRAMES');
const String _sticker = String.fromEnvironment(
  'STICKER',
  defaultValue: 'assets/media/square.json',
);

/// The whole editor, 390 points wide.
final class _Editor {
  _Editor(this.tester, this.name);

  final WidgetTester tester;
  final String name;
  final Directory directory = Directory.systemTemp.createTempSync('mpx_moving');
  final MovingStickers stickers = MovingStickers();
  late final EmojiPanel emoji = EmojiPanel(stickers);
  final GlobalKey _boundary = GlobalKey();
  final GlobalKey<NavigatorState> _navigator = GlobalKey();
  late final EditFiles files = EditFiles.directory('${directory.path}/edits');
  Future<EditResult?>? _result;
  EditSurfaceController? _surface;

  Future<EditSurfaceController> open(EditItem item, {EditResult? saved}) async {
    await tester.pumpWidget(
      Center(
        child: SizedBox(
          width: 390,
          height: 580,
          child: RepaintBoundary(
            key: _boundary,
            child: MediaQuery(
              data: MediaQueryData(
                size: const Size(390, 580),
                devicePixelRatio: tester.view.devicePixelRatio,
              ),
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                navigatorKey: _navigator,
                home: const Scaffold(),
              ),
            ),
          ),
        ),
      ),
    );
    await wait(600);
    _result = MediaEditor.open(
      _navigator.currentContext!,
      item: item,
      scenario: EditScenario.attach,
      files: files,
      encoder: const PlatformPixelEncoder(),
      saved: saved?.encoded,
      policy: (_) => EditPolicy.$Android,
      slots: EditSlots(pickEntity: stickers.pick, textPanel: emoji),
      entityPicture: stickers.pictureOf,
    );
    EditSurfaceController? surface;
    await until(() {
      final shown = find.byType(EditSurface).evaluate();
      if (shown.isEmpty) return false;
      surface = (shown.last.widget as EditSurface).controller;
      return surface!.session.value is EditSessionState$Editing &&
          surface!.value.isResting;
    });
    await wait(600);
    _surface = surface;
    return surface!;
  }

  void addSticker(EditSurfaceController surface) =>
      surface.session.entities.add(
        EntityPick.host(
          content: const HostContentKey(_sticker),
          size: SourceSize(1, 1),
          animated: true,
        ),
      );

  /// Types a text whose middle character is the sticker, from the panel, and
  /// leaves the tool.
  Future<void> typeEmoji(
    EditSurfaceController surface, {
    bool playsInField = true,
  }) async {
    expect(surface.enter(EditTool.text), isTrue);
    await until(() => surface.value.isResting);
    final entities = surface.session.entities
      ..addText()
      ..restyle(size: entitiesSize, style: EntityTextStyle.filled);
    await wait(300);
    entities.editText('a');
    expect(surface.toggleTextPanel(), isTrue);
    await wait(600);
    entities.insert('*', picture: const HostContentKey(_sticker));
    await wait(100);
    entities.insert('b');
    await wait(500);
    // The caret is there too: it blinks twice a second.
    expect(await changes(), playsInField ? greaterThan(3) : lessThan(4));
    expect(entities.value.part!.entities.last, isA<EditEntity$Text>());
    entities.commitEdit();
    await wait(300);
    expect(emoji.isOpen.value, isFalse);
    surface.accept();
    await until(() => surface.value.tool == null && surface.value.isResting);
  }

  static const double entitiesSize = 2 / 9;

  Future<EditResult> done(EditSurfaceController surface) async {
    final clock = Stopwatch()..start();
    if (surface.value.tool != null) {
      surface.accept();
      await until(() => surface.value.tool == null && surface.value.isResting);
    }
    expect(surface.done(), isTrue);
    EditResult? made;
    var isOver = false;
    final result = _result!.then((result) {
      made = result;
      isOver = true;
    });
    await until(() => isOver);
    await result;
    debugPrint('$name: made in ${clock.elapsedMilliseconds} ms: $made');
    return made!;
  }

  Future<void> wait(int milliseconds) =>
      tester.pump(Duration(milliseconds: milliseconds));

  Future<void> until(bool Function() condition) async {
    final clock = Stopwatch()..start();
    while (!condition()) {
      if (clock.elapsed > const Duration(seconds: 40)) {
        fail('It never came: ${_surface?.session.value}');
      }
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  int _shots = 0;

  /// The pixels on the screen now.
  Future<Uint8List> shot() async {
    final render =
        _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 2);
    if (_framesDirectory.isNotEmpty) {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      write('${name}_${_shots++}.png', png!.buffer.asUint8List());
    }
    final data = await image.toByteData();
    image.dispose();
    return data!.buffer.asUint8List();
  }

  static void write(String name, Uint8List bytes) {
    if (_framesDirectory.isEmpty) return;
    File('$_framesDirectory/$name')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(bytes);
  }

  /// How many of some pictures of the screen, an eighth of a second apart,
  /// are unlike the one before.
  Future<int> changes() async {
    var changes = 0;
    var last = await shot();
    for (var i = 0; i < 5; i++) {
      await wait(125);
      final next = await shot();
      if (!listEquals(last, next)) changes++;
      last = next;
    }
    return changes;
  }

  /// What [result] has for an export.
  Future<void> look(EditResult result) async {
    String pathOf(RecipeAssetId name) => files.pathOf(name)!;
    for (final name in result.files) {
      final file = File(pathOf(name));
      expect(file.existsSync(), isTrue, reason: '$name');
      debugPrint('${this.name}: ${name.value} ${file.lengthSync()} bytes');
      if (!name.value.endsWith('.mpxf')) {
        write('${this.name}_${name.value}', file.readAsBytesSync());
      }
    }
    final overlay = result.motion!.overlays.single;
    final loop = FrameLoopFile.read(
      File(pathOf(overlay.loop)).readAsBytesSync(),
    );
    debugPrint('$name: ${loop.loop}');
    expect(loop.loop.length, greaterThan(1));
    expect(listEquals(loop.pixelsOf(0), loop.pixelsOf(1)), isFalse);
    expect(loop.pixelsOf(0).any((value) => value != 0), isTrue);
  }

  /// Prepares the file at [path] with [result], as a host does to send it.
  Future<PreparedMedia> export(
    String path,
    EditResult result, {
    required PreparationIntent intent,
  }) async {
    final clock = Stopwatch()..start();
    final prepared =
        await CaptureMediaPreparation(
              preparer: MediaPreparer(
                codec: const PlatformPreparationCodec(),
                transcoder: const PlatformTranscoder(),
                outputDirectory: '${directory.path}/prepared',
              ),
              policy: PreparationPolicy.$Android,
            )
            .prepare(
              PreparationInput(
                path,
                edits: PreparationEdits(
                  directory: '${directory.path}/edits',
                  recipe: result.recipe,
                  settings: result.settings,
                  overlay: result.overlay,
                  still: result.stillFile,
                  motion: result.motion,
                ),
              ),
              intent,
            )
            .result;
    debugPrint(
      '$name: exported in ${clock.elapsedMilliseconds} ms: '
      '${prepared.dimensions}, ${prepared.duration}',
    );
    write('${name}_export.mp4', File(prepared.path).readAsBytesSync());
    return prepared;
  }

  /// Holds frames of the exported video to what the editor's preview shows at
  /// their time, over [sourceAt]: no more than [most] of 255 apart.
  Future<void> compare(
    PlayerPool player,
    EditResult result, {
    required Future<EditSource> Function(Duration time) sourceAt,
    required double most,
  }) async {
    final frames = player.openFrames(_exported);
    final period = result.motion!.overlays.single.period;
    try {
      for (final part in const [0.3, 0.45, 0.55, 0.7]) {
        final frame = (await frames.frameAt(period * part))!;
        final size = Size(
          frame.image.width.toDouble(),
          frame.image.height.toDouble(),
        );
        Future<ui.Image> shownAt(Duration time) async =>
            _preview(await sourceAt(frame.time), result, time, size);
        // A coarse time scale may put a frame a little before its own time.
        final time = frame.time + const Duration(microseconds: 500);
        final same = await shownAt(time);
        final apart = await _apart(frame.image, same);
        // Four frames of the loop before and after are both further from it.
        final others = <double>[];
        for (final shift in const [-4, 4]) {
          final other = await shownAt(
            time + period + const Duration(seconds: 1) * (shift / 30),
          );
          others.add(await _apart(frame.image, other));
          other.dispose();
        }
        final nearest = others.reduce(math.min);
        debugPrint(
          '$name: ${frame.time}: ${apart.toStringAsFixed(2)} of 255 from the '
          'editor, ${nearest.toStringAsFixed(2)} from it four frames away',
        );
        if (_framesDirectory.isNotEmpty) {
          for (final (kind, image) in [('out', frame.image), ('in', same)]) {
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            write('${name}_${part}_$kind.png', png!.buffer.asUint8List());
          }
        }
        same.dispose();
        frame.dispose();
        expect(apart, lessThan(most));
        expect(nearest, greaterThan(apart));
      }
    } finally {
      frames.release();
    }
  }

  // The editor's own preview, [time] after its start.
  Future<ui.Image> _preview(
    EditSource source,
    EditResult result,
    Duration time,
    Size size,
  ) async {
    final preview = await EditPreview.load(
      source,
      maxSide: result.recipe.source.size.width,
      recipe: result.recipe,
      content: RenderContent(entityPicture: stickers.pictureOf),
    );
    ui.Image draw() {
      final recorder = ui.PictureRecorder();
      preview.paint(Canvas(recorder), size);
      final picture = recorder.endRecording();
      final image = picture.toImageSync(size.width.ceil(), size.height.ceil());
      picture.dispose();
      return image;
    }

    await until(() {
      draw().dispose();
      return preview.isSettled && preview.motion.needsFrames.value;
    });
    var hasCome = false;
    preview.motion
      ..addListener(() => hasCome = true)
      ..advance(time);
    await until(() => hasCome);
    final image = draw();
    preview.dispose();
    return image;
  }

  // How far two pictures are apart on average, in the middle, where the
  // sticker is.
  static Future<double> _apart(ui.Image one, ui.Image other) async {
    final a = (await one.toByteData())!;
    final b = (await other.toByteData())!;
    final ui.Image(:width, :height) = one;
    final half = math.min(width, height) ~/ 5;
    var sum = 0;
    for (var y = height ~/ 2 - half; y < height ~/ 2 + half; y++) {
      for (var x = width ~/ 2 - half; x < width ~/ 2 + half; x++) {
        for (var channel = 0; channel < 3; channel++) {
          final at = (y * width + x) * 4 + channel;
          sum += (a.getUint8(at) - b.getUint8(at)).abs();
        }
      }
    }
    return sum / (4 * half * half * 3);
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox());
    emoji.dispose();
    stickers.dispose();
    directory.deleteSync(recursive: true);
  }
}

/// The native player over some files, one at a time in the process.
final class _Player {
  _Player._(this._readers, this._client, Map<MediaKey, String> paths)
    : pool = PlayerPool(
        backend: NativePlayerBackend(
          readers: _readers,
          sourcesOf: (key) => [PlayerSource.local(Uri.file(paths[key]!))],
        ),
      );

  static Future<_Player> open(
    Directory directory,
    Map<MediaKey, String> paths,
  ) async {
    final client = HttpBytesClient();
    final store = await BytesCache.open(directory: '${directory.path}/cache');
    return _Player._(
      NativeRangedReaders(RangedBytes(store: store, client: client)),
      client,
      paths,
    );
  }

  final NativeRangedReaders _readers;
  final HttpBytesClient _client;
  final PlayerPool pool;

  Future<void> close() async {
    pool.dispose();
    await _readers.close();
    await _client.close();
  }
}

const MediaKey _original = MediaKey.remote('original');
const MediaKey _exported = MediaKey.remote('exported');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  for (final inText in [false, true]) {
    testWidgets('over a photo it plays, goes as a loop and plays again'
        '${inText ? ', in a text' : ''}', (tester) async {
      final editor = _Editor(tester, inText ? 'photo_text' : 'photo');
      addTearDown(editor.close);
      final photo = await _drawnPhoto();
      final item = EditItem.photo(EditSource.bytes(photo));
      final surface = await editor.open(item);
      expect(await editor.changes(), 0);
      if (inText) {
        await editor.typeEmoji(surface);
      } else {
        editor.addSticker(surface);
      }
      surface.session.crop.turn();
      await editor.wait(500);
      expect(await editor.changes(), greaterThan(3));

      final result = await editor.done(surface);
      expect(result.becomesVideo, isTrue);
      expect(result.motionLoss, isNull);
      await editor.look(result);

      final again = await editor.open(item, saved: result);
      expect(await editor.changes(), greaterThan(3));
      again.session.discard();
      await editor.wait(600);

      final path = '${editor.directory.path}/photo.png';
      File(path).writeAsBytesSync(photo);
      final prepared = await editor.export(
        path,
        result,
        intent: const PreparationIntent.photo(),
      );
      expect(prepared.hasAudio, isFalse);
      final player = await _Player.open(editor.directory, {
        _exported: prepared.path,
      });
      await editor.compare(
        player.pool,
        result,
        sourceAt: (_) async => EditSource.bytes(photo),
        most: 5,
      );
      await player.close();
    });

    testWidgets('over a video it plays and stands with the video'
        '${inText ? ', in a text' : ''}', (tester) async {
      final editor = _Editor(tester, inText ? 'video_text' : 'video');
      addTearDown(editor.close);
      final clip = File('${editor.directory.path}/clip.mp4')
        ..writeAsBytesSync(
          (await rootBundle.load('assets/media/clip.mp4')).buffer.asUint8List(),
        );
      final paths = {_original: clip.path};
      final native = await _Player.open(editor.directory, paths);
      addTearDown(native.close);
      final player = PlayerVideoSurface(
        pool: native.pool,
        key: _original,
        effects: true,
      );
      final surface = await editor.open(
        EditItem.video(
          surface: player,
          source: await const PlatformTranscoder().probe(clip.path),
          sourceBytes: clip.lengthSync(),
        ),
      );
      player.pause();
      await editor.until(() => !player.state.value.playing);
      await editor.wait(600);
      if (inText) {
        await editor.typeEmoji(surface, playsInField: false);
      } else {
        editor.addSticker(surface);
      }
      await editor.wait(500);
      expect(await editor.changes(), 0);
      player.play();
      await editor.wait(300);
      expect(await editor.changes(), greaterThan(3));

      final result = await editor.done(surface);
      expect(result.becomesVideo, isFalse);
      await editor.look(result);
      player.release();

      final prepared = await editor.export(
        clip.path,
        result,
        intent: const PreparationIntent.video(),
      );
      paths[_exported] = prepared.path;
      final frames = native.pool.openFrames(_original);
      final size = result.recipe.source.size;
      await editor.compare(
        native.pool,
        result,
        sourceAt: (time) async =>
            EditSource.image((await frames.frameAt(time))!.image, size: size),
        // Its 144 lines have half as many of colour: every edge is a little off.
        most: 16,
      );
      frames.release();
    });
  }
}

Future<Uint8List> _drawnPhoto() async {
  const size = Size(3000, 2000);
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Offset.zero & size,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        size.bottomRight(Offset.zero),
        const [Color(0xFF4A90D9), Color(0xFFFFC46B)],
      ),
  );
  final image = await recorder.endRecording().toImage(3000, 2000);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
