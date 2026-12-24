# mpx_editor

Optional photo and video editor for mpx: headless tools over an edit recipe,
a render layer, and a ready editor with scenarios.

> Early: this version holds the scenarios, the tool policy, the tokens and the
> render of the geometry; the tools and the editor itself follow.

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

## Features

- Scenarios: `attach`, `replace`, `avatar`, `avatarCropOnly`, `sticker`,
  `wallpaper`
- Tools per scenario, kind of source and platform; a host changes them only
  within what works there
- `EditPolicy` presets for Android, iOS, desktop and web; the web's follows
  the window's width and what the user points with
- `EditRender.still`: SDR sRGB, 2560 on the longer side unless the spec says
  otherwise, with progress and cancellation; `EditPreview` for the screen
- `EditorTokens`, `EditorLabels` and `EditorMotion` for the look

## Docs

- [Spec](../../docs/spec.md)
- [Package topology (ADR 0001)](../../docs/adr/0001-package-topology.md)
- [Media editor (ADR 0014)](../../docs/adr/0014-media-editor.md)
