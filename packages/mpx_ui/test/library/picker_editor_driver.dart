import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';

/// A page that notes what the editor asks of it.
final class FakeEditPage implements PickerEditPage {
  bool canBeHeld = true;
  void Function()? onBack;
  int holds = 0;
  int releases = 0;
  final List<(MediaKey, EditedPicture?)> prepared = [];

  bool get isHeld => holds > releases;

  @override
  bool hold(void Function() onBack) {
    if (!canBeHeld) return false;
    this.onBack = onBack;
    holds++;
    return true;
  }

  @override
  void release() => releases++;

  @override
  Future<void> whenAtRest() async {}

  @override
  Future<void> prepare(MediaKey key, EditedPicture? picture) async =>
      prepared.add((key, picture));
}

/// A [PickerEditor] over drawn photos of a fake library's sizes, kept in
/// memory.
final class PickerEditorDriver {
  PickerEditorDriver({
    EditScenario scenario = EditScenario.attach,
    Map<MediaKey, EditResult> results = const {},
    bool hasVideos = false,
    EntityPicture? entityPicture,
    bool hasExcerpts = false,
  }) {
    editor = PickerEditor(
      sourceOf: (asset, cancellation) async {
        opened.add(asset);
        if (failure case final failure?) throw failure;
        final size = asset.dimensions!;
        final recorder = ui.PictureRecorder();
        ui.Canvas(
          recorder,
        ).drawColor(const ui.Color(0xFF3366CC), ui.BlendMode.src);
        final image = await recorder.endRecording().toImage(
          size.width ~/ 20,
          size.height ~/ 20,
        );
        lent++;
        return PickerEditSource(
          EditSource.image(image, size: size),
          onRelease: () {
            lent--;
            image.dispose();
          },
        );
      },
      videoOf: hasVideos ? _videoOf : null,
      excerpts: hasExcerpts ? excerpts : null,
      files: files,
      encoder: pixels,
      scenario: scenario,
      results: results,
      entityPicture: entityPicture,
      onChanged: (key, result) => changes.add((key, result)),
    );
    if (hasExcerpts) files.directory = '/edits';
    addTearDown(players.dispose);
    addTearDown(editor.dispose);
  }

  // As a host does: the player is the viewer's, and a probe read the file.
  Future<PickerEditVideo> _videoOf(
    LibraryAsset asset,
    CancellationToken cancellation, {
    required bool effects,
  }) async {
    opened.add(asset);
    if (failure case final failure?) throw failure;
    final surface = PlayerVideoSurface(
      pool: players,
      key: keyOf(asset),
      effects: effects,
    );
    lent++;
    return PickerEditVideo(
      surface: surface,
      source: SourceVideo(
        dimensions: asset.dimensions!,
        duration: backend.duration,
        codec: SourceCodec.h264,
        videoBitrate: 8000000,
        frameRate: 25,
        hasAudio: true,
        isEncodable: isEncodable,
      ),
      sourceBytes: asset.byteSize,
      path: '/clip.mp4',
      players: players,
      onRelease: () {
        lent--;
        surface.release();
      },
    );
  }

  /// Whether the device makes other videos of those opened.
  bool isEncodable = true;

  final FakePlayerBackend backend = FakePlayerBackend(
    videoSize: const ui.Size(1920, 1080),
    duration: const Duration(seconds: 20),
  );

  /// The test makes and fails them.
  final FakeVideoExcerpts excerpts = FakeVideoExcerpts();

  /// The players of excerpts that are open.
  List<FakePlayerEngine> get excerptPlayers => [
    for (final engine in backend.live)
      if (ExcerptPlayerSources.handles(engine.key)) engine,
  ];

  late final PlayerPool players = PlayerPool(backend: backend);

  /// The [index]th video of the library.
  static LibraryAsset video([int index = 0]) => photo(3 + 4 * index);

  /// The video on the page, open.
  PickerVideoDesk get desk => editor.desk.value!;
  VideoEditController get tools => desk.session!.video!;

  /// Puts [asset] on the page and waits until it is open.
  Future<void> showVideo(WidgetTester tester, [LibraryAsset? asset]) async {
    editor.show(asset ?? video(), policy: EditPolicy.$Android);
    await until(tester, () => desk.isOpen);
  }

  EditResult? resultOf(LibraryAsset asset) =>
      editor.results.value[keyOf(asset)];

  late final PickerEditor editor;
  final FakeEditFiles files = FakeEditFiles();
  final FakePixelEncoder pixels = FakePixelEncoder();
  final FakeEditPage page = FakeEditPage();
  final List<LibraryAsset> opened = [];
  final List<(MediaKey, EditResult?)> changes = [];

  /// How many originals are held.
  int lent = 0;

  /// Fails the next originals with this, while it is set.
  Exception? failure;

  static LibraryAsset photo([int index = 0]) => FakeMediaLibrary.assetAt(index);

  static MediaKey keyOf(LibraryAsset asset) => PickerCaptureKeys.keyOf(asset);

  PickerEditState get state => editor.state.value;

  EditSurfaceController get surface => (state as PickerEditState$Open).surface;

  bool enter({
    EditTool tool = EditTool.brush,
    LibraryAsset? asset,
    EditPolicy policy = EditPolicy.$Android,
  }) => editor.enter(asset ?? photo(), tool, page: page, policy: policy);

  bool setHd({required bool photoHd, LibraryAsset? asset}) => editor.setPhotoHd(
    asset ?? photo(),
    photoHd: photoHd,
    policy: EditPolicy.$Android,
    page: page,
  );

  /// Lets real work and frames go on until [condition] holds. An open surface
  /// without its widget is given its time here.
  Future<void> until(
    WidgetTester tester,
    bool Function() condition, {
    bool hasWidget = false,
  }) async {
    for (var i = 0; !condition(); i++) {
      if (i > 300) fail('It never came: $state');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      if (!hasWidget) {
        if (state case PickerEditState$Open(:final surface)) {
          surface.advance(const Duration(milliseconds: 50));
        }
      }
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// Enters [tool] and waits until it is there.
  Future<void> goInto(
    WidgetTester tester, {
    EditTool tool = EditTool.brush,
    LibraryAsset? asset,
  }) async {
    expect(enter(tool: tool, asset: asset), isTrue);
    await untilInTool(tester);
  }

  Future<void> untilInTool(WidgetTester tester, {bool hasWidget = false}) =>
      until(tester, hasWidget: hasWidget, () {
        final now = state;
        return now is PickerEditState$Open &&
            now.surface.value.tool != null &&
            now.surface.value.isResting;
      });

  Future<void> untilIdle(WidgetTester tester, {bool hasWidget = false}) =>
      until(tester, () => state is PickerEditState$Idle, hasWidget: hasWidget);

  /// One change: a shape more.
  void draw() => surface.session.paint
    ..addShape(PaintShapeKind.ellipse)
    ..releaseShape();
}
