# mpx_editor

Optional photo and video editor for mpx: headless tools over an edit recipe,
a render layer, and a ready editor with scenarios.

> Early: this version holds the scenarios, the tool policy, the tokens, the
> crop, the colour tools, the entities and the video tools without their views,
> and the render of the first three; the other tools and the editor itself
> follow.

## Install

Not published yet. Depend on it from git:

```yaml
dependencies:
  mpx_editor:
    git:
      url: https://github.com/itsezlife/mpx.git
      path: packages/mpx_editor
```

## Usage

A scenario says what an edit is for. It is const data, so a host makes its
own, or changes a shipped one:

```dart
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

final banner = EditScenario.avatarCropOnly.copyWith(
  name: 'banner',
  frame: const CropFrame.locked(ratio: 3),
  output: const OutputSpec(maxSide: 1500),
);
```

A recipe becomes a file without any widget. The encoder is a seam of
`mpx_core`, implemented by `mpx_capture`:

```dart
final still = await EditRender.still(
  source: EditSource.file(path),
  recipe: recipe,
  output: const OutputSpec(maxSide: 800),
  encoder: const PlatformPixelEncoder(), // package:mpx_capture
  outputPath: '${directory.path}/edited.jpg',
);
// still.format, still.size, still.path
```

`EditPreview` draws the same picture while the recipe changes:

```dart
final preview = await EditPreview.load(EditSource.file(path), maxSide: 1200);
preview.recipe = preview.recipe.withGeometry(geometry); // notifies
preview.paint(canvas, size); // in a painter; keep the shape of preview.frame
```

A policy says how the editor behaves on the platform. Turn tools on or off
for every editor below:

```dart
EditPolicyScope(
  policy: (preset) => preset.copyWith(
    turnedOn: {EditTool.wheel},
    turnedOff: {EditTool.stickers},
  ),
  child: app,
);
```

A tool is a controller that needs no widget. The crop takes and gives the
recipe's geometry:

```dart
final crop = CropController(
  source: const MediaDimensions(4000, 3000),
  frame: const CropFrame.locked(ratio: 1, shape: CropShape.ellipse()),
);
crop
  ..turn()
  ..mirror();
final geometry = crop.value.geometry;
```

The colour tools work the same way. Draw what `shown` says and the picture
follows every move of a slider:

```dart
final adjust = AdjustController(part: preview.recipe.adjust);
adjust.addListener(() {
  preview.recipe = preview.recipe.withAdjust(adjust.value.shown);
});
adjust.setValue(AdjustTool.contrast, 0.3);
```

Texts, the host's stickers and photos are one more controller. The host
names its content by a key and gives its picture when the render asks:

```dart
final entities = EntitiesController(source: const MediaDimensions(4000, 3000));
await entities.pick(() async => EntityPick.host(
  content: const HostContentKey('sticker/42'),
  size: SourceSize(512, 512),
));
final part = entities.value.part;

final content = RenderContent(
  entityPicture: (key, maxSide) => stickerImage(key.value, maxSide),
);
```

The video tools work on a `VideoSurface` and what a transcoder read from the
file:

```dart
final video = VideoEditController(
  surface: surface, // package:mpx_ui: PlayerVideoSurface
  source: await transcoder.probe(path), // package:mpx_capture
  sourceBytes: await File(path).length(),
  policy: VideoEditPolicy.$Android,
  limits: const VideoEditLimits(uploadLimit: 2000 * 1024 * 1024),
  memory: memory, // your key-value store behind EditorMemory
);
video
  ..toggleMute()
  ..moveHandle(VideoHandle.end, const Duration(seconds: 8));

final part = video.value.part; // for the recipe
final settings = video.settingsOver(const ExportSettings());
final bytes = video.value.output.estimatedBytes;
final refusal = video.value.refusal; // null when it can be finished
```

A timeline calls `layout` with the place of its strip, draws `strip` and the
handles at `xOf`, and passes pointers on.

## Features

- Scenarios: `attach`, `replace`, `avatar`, `avatarCropOnly`, `sticker`,
  `wallpaper`
- Tools per scenario, kind of source and platform; a host changes them only
  within what works there
- `EditPolicy` presets for Android, iOS, desktop and web; the web's follows
  the window's width and what the user points with
- `EditRender.still`: SDR sRGB, 2560 on the longer side unless the spec says
  otherwise, with progress and cancellation; `EditPreview` for the screen
- `CropController`: a free or a fixed frame, pan, zoom, handles, an angle
  wheel, quarter turns, mirror and ratios, with `CropPolicy` and `CropMotion`
  presets per platform
- `AdjustController`: exposure, contrast, saturation, warmth, fade,
  highlights, shadows, vignette, grain and tints; sliders, hold to compare and
  reset, with an `AdjustPolicy` preset per platform
- `EntitiesController`: move, scale and turn with one or two fingers, a
  trackpad or handles, snapping, a menu, texts in place, with
  `EntitiesPolicy` presets per platform
- `VideoEditController`: trim with three handles, a strip that zooms in,
  playback inside the trim, mute, quality steps, cover and avatar still, and
  the size of the result against an upload limit
- `EditorTokens`, `EditorLabels` and `EditorMotion` for the look

## Docs

- [Spec](../../docs/spec.md)
- [Package topology (ADR 0001)](../../docs/adr/0001-package-topology.md)
- [Media editor (ADR 0014)](../../docs/adr/0014-media-editor.md)
