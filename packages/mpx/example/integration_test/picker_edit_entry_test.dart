/// Enters and leaves the editor's tools on the picker's viewer page and
/// measures the picture's place in every frame drawn
/// (`flutter test integration_test/picker_edit_entry_test.dart -d macos`).
///
/// With `--dart-define=FRAMES=DIR` every sixth frame is also written there; on macOS
/// `DIR` must be one the app's sandbox lets it write to.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';

const String _framesDirectory = String.fromEnvironment('FRAMES');

// A photo of the test: paper with a blue block in its middle, away from the
// shade under the page's bars: its place and size tell the photo's.
const Color _paper = Color(0xFFFFA030);
const Color _ink = Color(0xFF0000FF);
const double _blockFrom = 0.3;
const double _blockTo = 0.7;

final class _Drawn implements ContentFetcher {
  _Drawn(this.files) : _edits = EditedFetcher(files);

  final EditFiles files;
  final EditedFetcher _edits;
  final Map<LibraryAssetId, Uint8List> photos = {};

  @override
  Future<FetchedContent> fetch(FetchRequest request) async =>
      switch (LibraryKeys.read(request.descriptor.key)) {
        final target? => FetchedContent.bytes(photos[target.asset]!),
        null => _edits.fetch(request),
      };

  @override
  bool needsDownload(MediaKey key) => false;

  Future<void> draw(LibraryAsset asset) async {
    final MediaDimensions(:width, :height) = asset.dimensions!;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawColor(_paper, BlendMode.src);
    canvas.drawRect(
      Rect.fromLTRB(
        width * _blockFrom,
        height * _blockFrom,
        width * _blockTo,
        height * _blockTo,
      ),
      Paint()..color = _ink,
    );
    final image = await recorder.endRecording().toImage(width, height);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    photos[asset.id] = data!.buffer.asUint8List();
  }
}

/// The block's sides in one frame, in points.
typedef _Box = ({double left, double top, double right, double bottom});

final class _Recorder {
  _Recorder(this.boundary, this.surfaceOf, this.tag);

  static const double ratio = 2;

  final GlobalKey boundary;

  /// Begins the names of the frames written.
  final String tag;
  final EditSurfaceController? Function() surfaceOf;

  final List<(String, Future<_Box?>)> _frames = [];
  bool _isOn = false;
  int _written = 0;

  void start() {
    _isOn = true;
    _frames.clear();
    WidgetsBinding.instance.addPostFrameCallback(_onFrame);
  }

  Future<List<(String, _Box?)>> stop() async {
    _isOn = false;
    return [for (final (phase, box) in _frames) (phase, await box)];
  }

  void _onFrame(Duration _) {
    if (!_isOn) return;
    final render = boundary.currentContext!.findRenderObject()!;
    final surface = surfaceOf();
    final phase = surface == null
        ? 'page'
        : 'panel ${surface.panel.value.toStringAsFixed(3)} '
              'bars ${surface.bars.value.toStringAsFixed(3)}';
    final image = (render as RenderRepaintBoundary).toImageSync(
      pixelRatio: ratio,
    );
    _frames.add((phase, _measure(image)));
    WidgetsBinding.instance
      ..addPostFrameCallback(_onFrame)
      ..scheduleFrame();
  }

  Future<_Box?> _measure(ui.Image image) async {
    final width = image.width;
    final height = image.height;
    final number = _written++;
    if (_framesDirectory.isNotEmpty && number % 6 == 0) {
      final name = '${tag}_${'$number'.padLeft(4, '0')}';
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_framesDirectory/$name.png')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    }
    final data = await image.toByteData();
    image.dispose();
    // How much of the ink is in a pixel, 0 to 1: the paper is all red.
    double at(int x, int y) => 1 - data!.getUint8((y * width + x) * 4) / 0xFF;

    // Whole pixels first: what is drawn over the block leaves its sides, and
    // the tools' own blue is below.
    bool isInk(int x, int y) =>
        at(x, y) > 0.9 && data!.getUint8((y * width + x) * 4 + 2) > 0xC0;
    (int, int, int, int)? block;
    for (var y = 0; y < height * 0.78; y++) {
      for (var x = 0; x < width; x++) {
        if (!isInk(x, y)) continue;
        final (l, t, r, b) = block ?? (x, y, x, y);
        block = (x < l ? x : l, y < t ? y : t, x > r ? x : r, y > b ? y : b);
      }
    }
    if (block == null) return null;
    final (l, t, r, b) = block;
    // Then the parts of the pixels a side is spread over, near a corner: their
    // sum is the same however sharp it is.
    double spread(double Function(int step) at) =>
        [for (var i = -3; i <= 4; i++) at(i)].reduce((a, b) => a + b) - 4;
    final x = l + (r - l) ~/ 10;
    final y = t + (b - t) ~/ 10;
    final left = l - spread((i) => at(l - i, y));
    final right = r + 1 + spread((i) => at(r + i, y));
    final top = t - spread((i) => at(x, t - i));
    final bottom = b + 1 + spread((i) => at(x, b + i));
    return (
      left: left / ratio,
      top: top / ratio,
      right: right / ratio,
      bottom: bottom / ratio,
    );
  }
}

double _apart(_Box a, _Box b) => [
  (a.left - b.left).abs(),
  (a.top - b.top).abs(),
  (a.right - b.right).abs(),
  (a.bottom - b.bottom).abs(),
].reduce((a, b) => a > b ? a : b);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  for (final withSlot in const [true, false]) {
    testWidgets('the picture stays in its place, '
        '${withSlot ? 'with' : 'without'} a bar of the host', (tester) async {
      final directory = Directory.systemTemp.createTempSync('mpx_edit_entry');
      final files = EditFiles.directory('${directory.path}/edits');
      final drawn = _Drawn(files);
      final library = FakeMediaLibrary();
      LibraryAsset asset(String id, int width, int height) => LibraryAsset(
        id: LibraryAssetId(id),
        kind: LibraryAssetKind.photo,
        dimensions: MediaDimensions(width, height),
        created: DateTime.utc(2026),
      );
      final assets = [asset('wide', 3000, 1999), asset('tall', 1501, 2600)];
      for (final asset in assets) {
        await drawn.draw(asset);
      }
      library.insert(assets);

      final pipeline = AssetPipeline(
        fetcher: drawn,
        decoders: DecoderRegistry()
          ..register(MediaKind.still, const ImageCodecDecoder()),
      );
      final clock = PlaybackClock(ticks: SchedulerPlaybackTickSource());
      final scope = AssetCacheScope(producer: pipeline, clock: clock);
      final selection = OrderedPickerSelection();
      final editor = PickerEditor(
        sourceOf: (asset, _) async =>
            PickerEditSource(EditSource.bytes(drawn.photos[asset.id]!)),
        files: files,
        encoder: const PlatformPixelEncoder(),
      );
      final boundary = GlobalKey();
      await tester.pumpWidget(
        Center(
          child: SizedBox(
            width: 390,
            height: 580,
            child: RepaintBoundary(
              key: boundary,
              child: MediaQuery(
                data: MediaQueryData(
                  size: const Size(390, 580),
                  devicePixelRatio: tester.view.devicePixelRatio,
                  padding: const EdgeInsets.only(top: 24, bottom: 20),
                  viewPadding: const EdgeInsets.only(top: 24, bottom: 20),
                ),
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  home: AssetCacheProvider(
                    scope: scope,
                    child: LibraryPicker(
                      library: library,
                      selection: selection,
                      editor: editor,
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
                      viewerBottomBuilder: !withSlot
                          ? null
                          : (context, item) => const SizedBox(
                              height: 48,
                              child: Center(
                                child: Text(
                                  'Add a caption',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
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
      Future<void> until(bool Function() condition) async {
        final clock = Stopwatch()..start();
        while (!condition()) {
          if (clock.elapsed > const Duration(seconds: 20)) {
            fail('It never came: ${editor.state.value}');
          }
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      EditSurfaceController? surface() => switch (editor.state.value) {
        PickerEditState$Open(:final surface) => surface,
        _ => null,
      };
      bool isInTool() =>
          surface()?.value.tool != null && surface()!.value.isResting;

      await wait(1500);
      await tester.tap(find.byType(LibraryGridCell).first);
      await wait(1500);
      final viewer = tester
          .widget<MediaViewer>(find.byType(MediaViewer))
          .controller!;

      final recorder = _Recorder(
        boundary,
        surface,
        withSlot ? 'bar' : 'no_bar',
      );
      final report = StringBuffer();
      Future<void> visit(
        String name,
        String tool, {
        required bool edits,
      }) async {
        recorder.start();
        await wait(100);
        await tester.tap(
          find.byWidgetPredicate(
            (widget) => widget is EditorPress && widget.label == tool,
          ),
        );
        await until(isInTool);
        await wait(300);
        if (edits) {
          surface()!.session.paint
            ..addShape(PaintShapeKind.ellipse)
            ..releaseShape();
          surface()!.accept();
        } else {
          surface()!.cancel();
        }
        await until(() => editor.state.value is PickerEditState$Idle);
        await wait(500);
        final frames = await recorder.stop();

        final rest = frames.first.$2!;
        var atRest = 0;
        var worst = 0.0;
        for (final (index, (phase, box)) in frames.indexed) {
          final isAtRest = phase == 'page' || phase.startsWith('panel 0.000');
          final off = box == null ? double.infinity : _apart(box, rest);
          final before = index == 0 ? null : frames[index - 1].$2;
          final moved = box == null || before == null
              ? 0.0
              : _apart(box, before);
          if (isAtRest) {
            atRest++;
            if (off > worst) worst = off;
          }
          debugPrintSynchronously(
            'FRAME $name $index $phase off ${off.toStringAsFixed(2)} '
            'moved ${moved.toStringAsFixed(2)}',
          );
        }
        report.writeln(
          'REPORT ${withSlot ? 'bar' : 'no bar'}, $name: ${frames.length} frames, $atRest at rest, '
          'dpr ${tester.view.devicePixelRatio}, at most ${worst.toStringAsFixed(2)} pt off',
        );
        // A pixel of a screen of two to a point.
        expect(worst, lessThan(0.5), reason: name);
      }

      for (final (index, name) in const ['wide', 'tall'].indexed) {
        viewer.jumpTo(index);
        await wait();
        await visit('$name, crop left', 'Crop', edits: false);
        await visit('$name, drawn on', 'Draw', edits: true);
        await visit('$name, edited, drawn on again', 'Draw', edits: true);
        await visit('$name, edited, crop left', 'Crop', edits: false);
      }
      '$report'.trim().split('\n').forEach(debugPrintSynchronously);

      await tester.pumpWidget(const SizedBox());
      editor.dispose();
      scope.dispose();
      pipeline.dispose();
      clock.dispose();
      selection.dispose();
      await library.dispose();
      directory.deleteSync(recursive: true);
    });
  }
}
