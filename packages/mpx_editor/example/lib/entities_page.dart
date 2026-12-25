import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor_example/drawn_photo.dart';

/// Texts and a sticker over a photo, edited in place, and the still of it.
class EntitiesPage extends StatefulWidget {
  const EntitiesPage({super.key});

  @override
  State<EntitiesPage> createState() => _EntitiesPageState();
}

class _EntitiesPageState extends State<EntitiesPage> {
  static const _colors = [
    EditColor(0xFFFFFFFF),
    EditColor(0xFFE53935),
    EditColor(0xFFFFD54F),
    EditColor(0xFF102040),
  ];

  static final _content = RenderContent(
    entityPicture: (key, maxSide) async => HostPicture.still(_sticker()),
  );

  ui.Image? _photo;
  EditPreview? _preview;
  EntitiesController? _entities;
  EditCanvasController? _canvas;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _canvas?.dispose();
    _entities?.dispose();
    _preview?.dispose();
    _photo?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final photo = await DrawnPhoto.image();
    final preview = await EditPreview.load(
      EditSource.image(photo),
      maxSide: photo.width,
      content: _content,
    );
    if (!mounted) {
      preview.dispose();
      return photo.dispose();
    }
    final entities = EntitiesController(
      source: preview.sourceSize,
      textHint: 'Text',
    );
    entities.addListener(
      () => preview.recipe = preview.recipe.withEntities(
        entities.value.partUnderEdit,
      ),
    );
    setState(() {
      _photo = photo;
      _preview = preview;
      _entities = entities;
      _canvas = EditCanvasController(frame: preview.frame, tool: entities);
    });
  }

  // A disc with a hole, so that what is below shows.
  static ui.Image _sticker() {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawCircle(
      const Offset(128, 128),
      90,
      Paint()
        ..color = const Color(0xFF7E57C2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 60,
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(256, 256);
    picture.dispose();
    return image;
  }

  T _after<T>(List<T> all, T now) => all[(all.indexOf(now) + 1) % all.length];

  Future<void> _render() async {
    final entities = _entities!..commitEdit();
    final still = await EditRender.still(
      source: EditSource.image(_photo!),
      recipe: EditRecipe(
        source: RecipeSource(_preview!.sourceSize),
        entities: entities.value.part,
      ),
      encoder: const PlatformPixelEncoder(),
      content: _content,
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) =>
          Dialog(child: Image.memory(Uint8List.fromList(still.bytes!))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (preview, entities, canvas) = (_preview, _entities, _canvas);
    if (preview == null || entities == null || canvas == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final look = entities.look;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Texts and stickers'),
        actions: [TextButton(onPressed: _render, child: const Text('Render'))],
      ),
      body: EditCanvas(
        controller: canvas,
        preview: preview,
        overlay: EntityTextField(
          controller: entities,
          pictures: preview.pictures,
        ),
      ),
      bottomNavigationBar: BottomAppBar(
        child: ListenableBuilder(
          listenable: entities,
          builder: (context, _) => Row(
            children: [
              for (final (label, act) in [
                ('Text', entities.addText),
                (
                  'Sticker',
                  () => unawaited(
                    entities.pick(
                      () async => EntityPick.host(
                        content: const HostContentKey('disc'),
                        size: SourceSize(256, 256),
                      ),
                    ),
                  ),
                ),
                ('Edit', entities.startEdit),
                ('Style', entities.nextStyle),
                (
                  'Face',
                  () => entities.restyle(
                    typeface: _after([
                      ...entities.policy.typefaces.all.keys,
                    ], look.typeface),
                  ),
                ),
                (
                  'Side',
                  () => entities.restyle(
                    align: _after(EntityTextAlign.values, look.align),
                  ),
                ),
                (
                  'Colour',
                  () => entities.restyle(color: _after(_colors, look.color)),
                ),
                ('Delete', entities.remove),
              ])
                Expanded(
                  child: TextButton(
                    onPressed: () => setState(act),
                    child: Text(label, maxLines: 1),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
