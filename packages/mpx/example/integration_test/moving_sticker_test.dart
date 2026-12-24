/// A sticker that moves, over a photo and over a video in the whole editor, at
/// the width of a phone, with the real Lottie renderer, player and encoder
/// (`flutter test integration_test/moving_sticker_test.dart -d macos`).
///
/// With `--dart-define=FRAMES=DIR` what was shown and made is also written
/// there; on macOS `DIR` must be one the app's sandbox lets it write to.
/// `--dart-define=STICKER=assets/media/NAME` takes another of the app's files.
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
      slots: EditSlots(pickEntity: stickers.pick),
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

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox());
    stickers.dispose();
    directory.deleteSync(recursive: true);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('over a photo it plays, goes as a loop and plays again', (
    tester,
  ) async {
    final editor = _Editor(tester, 'photo');
    addTearDown(editor.close);
    final photo = await _drawnPhoto();
    final item = EditItem.photo(EditSource.bytes(photo));
    final surface = await editor.open(item);
    expect(await editor.changes(), 0);
    editor.addSticker(surface);
    await editor.wait(500);
    expect(await editor.changes(), greaterThan(3));

    final result = await editor.done(surface);
    expect(result.becomesVideo, isTrue);
    expect(result.motionLoss, isNull);
    await editor.look(result);

    final again = await editor.open(item, saved: result);
    expect(await editor.changes(), greaterThan(3));
    again.session.discard();
  });

  testWidgets('over a video it plays while the video stands', (tester) async {
    final editor = _Editor(tester, 'video');
    addTearDown(editor.close);
    final clip = File('${editor.directory.path}/clip.mp4')
      ..writeAsBytesSync(
        (await rootBundle.load('assets/media/clip.mp4')).buffer.asUint8List(),
      );
    final store = await BytesCache.open(
      directory: '${editor.directory.path}/cache',
    );
    final client = HttpBytesClient();
    final pool = PlayerPool(
      backend: NativePlayerBackend(
        readers: NativeRangedReaders(RangedBytes(store: store, client: client)),
        sourcesOf: (_) => [PlayerSource.local(Uri.file(clip.path))],
      ),
    );
    addTearDown(pool.dispose);
    final player = PlayerVideoSurface(
      pool: pool,
      key: const MediaKey.remote('clip'),
      effects: true,
    );
    addTearDown(player.release);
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
    editor.addSticker(surface);
    await editor.wait(500);
    expect(await editor.changes(), greaterThan(3));
    player.play();
    await editor.wait(300);
    expect(await editor.changes(), greaterThan(3));

    final result = await editor.done(surface);
    expect(result.becomesVideo, isFalse);
    await editor.look(result);
  });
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
