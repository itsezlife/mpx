import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor_example/drawn_photo.dart';
import 'package:mpx_editor_example/example_memory.dart';
import 'package:mpx_segmentation/mpx_segmentation.dart';

/// The whole editor in a route: a scenario, the behaviour of a platform, what
/// came of the last edit, and that one opened again.
class EditorPage extends StatefulWidget {
  const EditorPage({super.key});

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  static const List<EditScenario> _scenarios = [
    EditScenario.attach,
    EditScenario.avatar,
    EditScenario.avatarCropOnly,
    EditScenario.sticker,
    EditScenario.wallpaper,
  ];

  final EditFiles _files = EditFiles.memory();
  EditScenario _scenario = _scenarios.first;
  EditPlatform? _platform;
  ui.Image? _photo;
  EditResult? _result;
  bool _hasBars = false;
  bool _hasObjects = false;
  final PlatformSubjectSegmenter _segmenter = PlatformSubjectSegmenter();

  @override
  void initState() {
    super.initState();
    unawaited(_draw());
  }

  Future<void> _draw() async {
    final hasObjects = _hasObjects;
    final photo = await (hasObjects
        ? DrawnPhoto.objects()
        : DrawnPhoto.image());
    if (!mounted || hasObjects != _hasObjects) return photo.dispose();
    _photo?.dispose();
    setState(() => _photo = photo);
  }

  // What was made of the other picture goes with it.
  void _show({required bool hasObjects}) {
    setState(() {
      _hasObjects = hasObjects;
      _result = null;
    });
    unawaited(_draw());
  }

  @override
  void dispose() {
    _segmenter.dispose();
    _photo?.dispose();
    super.dispose();
  }

  // The behaviour of another platform, its tools included; here with the
  // cutout, which a computer leaves to the host.
  EditPolicy _policy(EditPolicy preset) {
    final platform = _platform;
    return platform == null
        ? preset.copyWith(turnedOn: {...preset.turnedOn, EditTool.cutout})
        : EditPolicy.forEnvironment(
            EditEnvironment(
              platform: platform,
              width: preset.environment.width,
              input: preset.environment.input,
            ),
          );
  }

  Future<void> _edit({EditResult? saved}) async {
    final result = await MediaEditor.open(
      context,
      item: EditItem.photo(EditSource.image(_photo!)),
      scenario: _scenario,
      files: _files,
      encoder: const PlatformPixelEncoder(),
      saved: saved?.encoded,
      settings: saved?.settings ?? const ExportSettings(),
      memory: ExampleMemory.instance,
      policy: _policy,
      entityPicture: (key, maxSide) async =>
          HostPicture.still(_Sticker.picture(key)),
      slots: EditSlots(
        top: _hasBars
            ? EditSlot(extent: 48, builder: (context, _) => const _Title())
            : null,
        bottom: _hasBars
            ? EditSlot(extent: 52, builder: (context, _) => const _Caption())
            : null,
        pickEntity: _pick,
        // The sun has no face; a host asks its detector.
        hasFace: (photo) async => false,
        segmenter: _segmenter,
      ),
    );
    if (!mounted || result == null) return;
    setState(() => _result = result);
  }

  Future<EntityPick?> _pick(EditContentRequest request) =>
      EditorSheet.show<EntityPick>(
        request.context,
        barrierLabel: 'Close',
        builder: (context) => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final name in _Sticker.names)
              TextButton(
                onPressed: () {
                  if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
                  Navigator.of(context).pop(
                    EntityPick.host(
                      content: HostContentKey(name),
                      size: SourceSize(256, 256),
                    ),
                  );
                },
                child: Text(name),
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final isReady = _photo != null;
    return Scaffold(
      appBar: AppBar(title: const Text('The whole editor')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final scenario in _scenarios)
                ChoiceChip(
                  label: Text(scenario.name),
                  selected: scenario == _scenario,
                  onSelected: (_) => setState(() => _scenario = scenario),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final platform in [null, ...EditPlatform.values])
                ChoiceChip(
                  label: Text(platform?.name ?? 'this platform'),
                  selected: platform == _platform,
                  onSelected: (_) => setState(() => _platform = platform),
                ),
            ],
          ),
          SwitchListTile(
            title: const Text('Objects to cut out (in the sticker)'),
            value: _hasObjects,
            onChanged: (value) => _show(hasObjects: value),
          ),
          SwitchListTile(
            title: const Text('Bars of the host'),
            value: _hasBars,
            onChanged: (value) => setState(() => _hasBars = value),
          ),
          Row(
            children: [
              FilledButton(
                onPressed: isReady ? _edit : null,
                child: const Text('Edit'),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: result == null ? null : () => _edit(saved: result),
                child: const Text('Edit again'),
              ),
            ],
          ),
          if (result != null) ...[
            const SizedBox(height: 16),
            Text('$result'),
            const SizedBox(height: 8),
            if (result.stillFile case final file?)
              switch (_files.sourceOf(file)) {
                EditSource$Bytes(:final bytes) => Image.memory(
                  bytes,
                  height: 360,
                ),
                _ => const SizedBox.shrink(),
              },
          ],
        ],
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title();

  @override
  Widget build(BuildContext context) =>
      const SizedBox(height: 48, child: Center(child: Text('To Ada')));
}

class _Caption extends StatelessWidget {
  const _Caption();

  @override
  Widget build(BuildContext context) => const Material(
    color: Color(0xCC000000),
    child: SizedBox(
      height: 52,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: TextField(
          decoration: InputDecoration(
            hintText: 'Add a caption',
            border: InputBorder.none,
          ),
        ),
      ),
    ),
  );
}

/// Two stickers drawn in code.
abstract final class _Sticker {
  static const List<String> names = ['ring', 'drop'];

  static ui.Image picture(HostContentKey key) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    if (key.value == 'ring') {
      canvas.drawCircle(
        const Offset(128, 128),
        90,
        Paint()
          ..color = const Color(0xFF7E57C2)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 60,
      );
    } else {
      canvas.drawPath(
        Path()
          ..moveTo(128, 10)
          ..cubicTo(210, 120, 230, 246, 128, 246)
          ..cubicTo(26, 246, 46, 120, 128, 10),
        Paint()..color = const Color(0xFF26A69A),
      );
    }
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(256, 256);
    } finally {
      picture.dispose();
    }
  }
}
