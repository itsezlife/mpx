import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor_example/drawn_photo.dart';

/// What the crop is for: its frame, and the shape its file is cut to.
enum _Use {
  free('Free', CropFrame.free(), OutputSpec(maxSide: 1280)),
  avatar(
    'Avatar',
    CropFrame.locked(ratio: 1, shape: CropShape.ellipse()),
    OutputSpec(maxSide: 800),
  ),
  sticker(
    'Sticker',
    CropFrame.locked(ratio: 1, shape: CropShape.roundedRect(0.125)),
    OutputSpec(
      maxSide: 512,
      format: StillFormat.png,
      alpha: true,
      clip: OutputClip.roundedRect(0.125),
    ),
  );

  const _Use(this.label, this.frame, this.output);

  final String label;
  final CropFrame frame;
  final OutputSpec output;
}

/// One tool alone: a crop to a file, with no session and no editor around it.
class CropPage extends StatefulWidget {
  const CropPage({super.key});

  @override
  State<CropPage> createState() => _CropPageState();
}

class _CropPageState extends State<CropPage> {
  ui.Image? _photo;
  EditPreview? _preview;
  CropController? _crop;
  _Use _use = _Use.free;
  EditPlatform? _platform;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _crop?.dispose();
    _preview?.dispose();
    _photo?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final photo = await DrawnPhoto.image();
    final preview = await EditPreview.load(
      EditSource.image(photo),
      maxSide: photo.width,
    );
    if (!mounted) {
      preview.dispose();
      return photo.dispose();
    }
    setState(() {
      _photo = photo;
      _preview = preview;
      _crop = _newCrop(preview);
    });
  }

  CropController _newCrop(EditPreview preview) => CropController(
    source: preview.sourceSize,
    frame: _use.frame,
    environment: _platform == null
        ? null
        : EditEnvironment(
            platform: _platform!,
            width: EditWidthClass.narrow,
            input: EditInputClass.pointer,
          ),
  );

  void _restart(VoidCallback change) {
    final old = _crop;
    setState(() {
      change();
      _crop = _newCrop(_preview!);
    });
    // The view is still on it until the frame is built.
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  Future<void> _save() async {
    final crop = _crop!;
    if (_isSaving || !crop.value.isReady) return;
    setState(() => _isSaving = true);
    try {
      final directory = await Directory.systemTemp.createTemp('crop');
      final still = await EditRender.still(
        source: EditSource.image(_photo!),
        recipe: EditRecipe(
          source: RecipeSource(_preview!.sourceSize),
          geometry: crop.value.geometry,
        ),
        output: _use.output,
        encoder: const PlatformPixelEncoder(),
        outputPath: '${directory.path}/crop.${_use.output.format.name}',
      );
      if (!mounted) return;
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => _SavedPage(still: still)));
      await directory.delete(recursive: true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (crop, preview) = (_crop, _preview);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Crop alone'),
        actions: [
          DropdownButton<EditPlatform?>(
            value: _platform,
            onChanged: preview == null
                ? null
                : (platform) => _restart(() => _platform = platform),
            items: [
              const DropdownMenuItem(child: Text('This platform')),
              for (final platform in EditPlatform.values)
                DropdownMenuItem(value: platform, child: Text(platform.name)),
            ],
          ),
          TextButton(
            onPressed: crop == null || _isSaving ? null : _save,
            child: const Text('Save'),
          ),
        ],
      ),
      body: crop == null || preview == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: CropView(controller: crop, preview: preview),
                ),
                _Controls(
                  crop: crop,
                  use: _use,
                  onUse: (use) => _restart(() => _use = use),
                ),
              ],
            ),
    );
  }
}

/// A host's own buttons over the controller.
class _Controls extends StatelessWidget {
  const _Controls({required this.crop, required this.use, required this.onUse});

  final CropController crop;
  final _Use use;
  final ValueChanged<_Use> onUse;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ValueListenableBuilder(
      valueListenable: crop,
      builder: (context, state, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (crop.hasWheel)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) => crop.startWheel(),
              onHorizontalDragUpdate: (details) =>
                  crop.moveWheel(details.delta.dx),
              onHorizontalDragEnd: (_) => crop.endWheel(),
              onHorizontalDragCancel: crop.endWheel,
              child: SizedBox(
                height: 48,
                child: Center(
                  child: Text(
                    '‹  drag to turn: ${state.angle.degrees.toStringAsFixed(1)}°  ›',
                  ),
                ),
              ),
            ),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<_Use>(
                showSelectedIcon: false,
                segments: [
                  for (final use in _Use.values)
                    ButtonSegment(value: use, label: Text(use.label)),
                ],
                selected: {use},
                onSelectionChanged: (uses) => onUse(uses.single),
              ),
              TextButton(onPressed: crop.turn, child: const Text('Turn')),
              TextButton(onPressed: crop.mirror, child: const Text('Mirror')),
              if (state.reset != CropReset.none)
                TextButton(onPressed: crop.reset, child: const Text('Reset')),
              for (final ratio in crop.ratios.take(5))
                TextButton(
                  onPressed: () => crop.setRatio(ratio),
                  child: Text(
                    _nameOf(ratio),
                    style: crop.isLockedTo(ratio)
                        ? const TextStyle(fontWeight: FontWeight.bold)
                        : null,
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );

  static String _nameOf(CropRatio ratio) => switch (ratio) {
    CropRatio$Free() => 'Free',
    CropRatio$Original() => 'Original',
    CropRatio$Of(:final width, :final height) => '$width:$height',
  };
}

/// The file, over a ground that shows what is cut out of it.
class _SavedPage extends StatelessWidget {
  const _SavedPage({required this.still});

  final RenderedStill still;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.teal,
    appBar: AppBar(
      title: Text(
        '${still.format.name}, ${still.size.width} x ${still.size.height}, '
        '${(still.byteSize / 1024).round()} KB',
      ),
    ),
    body: Center(child: Image.file(File(still.path!))),
  );
}
