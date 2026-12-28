import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../render/render_fixtures.dart';

/// Plays a host and its user on a session over the four coloured quarters
/// (80 x 60), without a widget.
final class SessionDriver {
  SessionDriver({
    EditItem? item,
    EditBrief brief = const EditBrief(tools: photoTools),
    EditPlatform platform = EditPlatform.android,
    int? historyDepth,
    bool? undoCrossesTools,
    EditFiles? files,
    PixelEncoder? encoder,
    AnimationEncoder? animationEncoder,
    Uint8List? saved,
    ExportSettings settings = const ExportSettings(),
    EntityPicture? entityPicture,
    EntitiesPolicy? entities,
  }) : files = files ?? FakeEditFiles() {
    this.encoder = encoder ?? pixels;
    final environment = EditEnvironment(
      platform: platform,
      width: EditWidthClass.narrow,
      input: EditInputClass.touch,
    );
    session = EditSession(
      item: item ?? _photo(),
      brief: brief,
      files: this.files,
      encoder: this.encoder,
      animationEncoder: animationEncoder,
      saved: saved,
      settings: settings,
      entityPicture: entityPicture ?? sticker,
      policy: EditSessionPolicy(
        environment: environment,
        historyDepth: historyDepth,
        entities: entities,
        undoCrossesTools:
            undoCrossesTools ??
            EditSessionPolicy.forEnvironment(environment).undoCrossesTools,
      ),
    );
    addTearDown(session.dispose);
    session.addListener(() => states.add(session.value));
  }

  /// A session that is open.
  static Future<SessionDriver> open({
    AnimationEncoder? animationEncoder,
    EditItem? item,
    EditBrief brief = const EditBrief(tools: photoTools),
    EditPlatform platform = EditPlatform.android,
    int? historyDepth,
    bool? undoCrossesTools,
    EditFiles? files,
    PixelEncoder? encoder,
    Uint8List? saved,
    ExportSettings settings = const ExportSettings(),
    EntityPicture? entityPicture,
    EntitiesPolicy? entities,
  }) async {
    final driver = SessionDriver(
      item: item,
      brief: brief,
      platform: platform,
      historyDepth: historyDepth,
      undoCrossesTools: undoCrossesTools,
      files: files,
      encoder: encoder,
      animationEncoder: animationEncoder,
      saved: saved,
      settings: settings,
      entityPicture: entityPicture,
      entities: entities,
    );
    expect(await driver.session.loaded, isA<EditSessionState$Editing>());
    return driver;
  }

  static EditItem _photo() {
    final image = RenderFixtures.quarters();
    addTearDown(image.dispose);
    return EditItem.photo(EditSource.image(image));
  }

  static const Set<EditTool> photoTools = {
    EditTool.frame,
    EditTool.wheel,
    EditTool.turn,
    EditTool.mirror,
    EditTool.ratios,
    EditTool.adjust,
    EditTool.brush,
    EditTool.shapes,
    EditTool.text,
    EditTool.stickers,
    EditTool.quality,
  };

  /// The picture of every sticker: flat magenta.
  static Future<HostPicture?> sticker(HostContentKey key, int maxSide) async =>
      HostPicture.still(
        RenderFixtures.draw(
          const MediaDimensions(8, 8),
          (canvas) =>
              canvas.drawColor(const ui.Color(0xFFFF00FF), ui.BlendMode.src),
        ),
      );

  late final EditSession session;
  final EditFiles files;
  final FakePixelEncoder pixels = FakePixelEncoder();
  late final PixelEncoder encoder;
  final List<EditSessionState> states = [];

  FakeEditFiles get fakeFiles => files as FakeEditFiles;
  EditRecipe get recipe => session.recipe.value!;
  EditSessionState$Editing get editing =>
      session.value as EditSessionState$Editing;

  // --- What the user does -----------------------------------------------------

  /// One step of the paint: a shape more.
  void addShape() => session.paint
    ..addShape(PaintShapeKind.ellipse)
    ..releaseShape();

  /// How many shapes and strokes there are.
  int get items => recipe.paint?.items.length ?? 0;

  /// The canvas at the picture's own size.
  static final CanvasView view = CanvasView(
    size: const ui.Size(80, 60),
    area: const ui.Rect.fromLTWH(0, 0, 80, 60),
    result: const ui.Rect.fromLTWH(0, 0, 80, 60),
    matrix: Float64List(16)
      ..[0] = 1
      ..[5] = 1
      ..[10] = 1
      ..[15] = 1,
  );

  /// A finger draws and stays down.
  void holdStroke() {
    session.paint
      ..viewChanged(view)
      ..pointerDown(_finger(10, 10))
      ..pointerMove(_finger(40, 30));
  }

  /// The finger that draws goes up, and what comes by itself after that, an
  /// arrow's head, is there.
  void releaseStroke() => session.paint
    ..pointerUp(_finger(40, 30))
    ..advance(const Duration(seconds: 1));

  /// A turn that is still on its way.
  void startTurn() => session.crop
    ..viewChanged(view)
    ..turn();

  static CanvasPointer _finger(double x, double y) => CanvasPointer(
    1,
    ui.Offset(x, y),
    kind: ui.PointerDeviceKind.touch,
    time: Duration.zero,
  );

  /// Lays the host's sticker [key] over the picture.
  void addSticker([String key = 'sticker/1']) => session.entities.add(
    EntityPick.host(content: HostContentKey(key), size: SourceSize(512, 512)),
  );

  // --- What comes out ---------------------------------------------------------

  /// Finishes, and waits for what comes of it.
  Future<EditResult?> finish() {
    expect(session.done(), isTrue);
    return session.result;
  }

  /// Waits until finishing has ended one way or the other.
  Future<EditSessionState> settled() async {
    while (session.value is EditSessionState$Finishing) {
      await pump();
    }
    return session.value;
  }

  /// Waits until [condition] holds.
  static Future<void> until(bool Function() condition) async {
    for (var i = 0; !condition(); i++) {
      if (i > 500) fail('It never came to that.');
      await pump();
    }
  }

  /// Lets real time pass, for the engine's threads.
  static Future<void> pump() =>
      Future<void>.delayed(const Duration(milliseconds: 5));

  /// The pixels of the preview.
  Future<PixelImage> shown() => RenderFixtures.shown(session.preview!);
}

/// Writes the fake's form to real files, as a platform's encoder writes its
/// own.
final class DiskEncoder implements PixelEncoder {
  final FakePixelEncoder _fake = FakePixelEncoder();

  @override
  Set<StillFormat> get formats => _fake.formats;

  @override
  Future<EncodedPixels> encode(
    PixelImage pixels, {
    required StillFormat format,
    int quality = 87,
    bool alpha = false,
    String? outputPath,
  }) async {
    final encoded = await _fake.encode(
      pixels,
      format: format,
      quality: quality,
      alpha: alpha,
    );
    if (outputPath == null) return encoded;
    await File(outputPath).writeAsBytes(encoded.bytes!);
    return EncodedPixels(
      format: encoded.format,
      size: encoded.size,
      byteSize: encoded.byteSize,
    );
  }

  /// The pixels in the file at [path].
  static PixelImage read(String path) =>
      FakePixelEncoder.decode(File(path).readAsBytesSync());
}
