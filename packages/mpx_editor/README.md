# mpx_editor

Optional photo and video editor for mpx: headless tools over an edit recipe,
a render layer, and a ready editor with scenarios.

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

The whole editor in a route:

```dart
final result = await MediaEditor.open(
  context,
  item: EditItem.photo(EditSource.file(path)),
  scenario: EditScenario.attach,
  files: EditFiles.directory('${support.path}/edits'),
  encoder: const PlatformPixelEncoder(), // package:mpx_capture
  saved: draft.edit, // EditResult.encoded of the last time, or null
);
if (result != null) show(result.still!.path); // null: closed or unchanged
```

A host with a page of its own mounts the same editor as a widget:

```dart
final surface = EditSurfaceController(
  session: session,
  slots: EditSlots(
    bottom: EditSlot(
      extent: 56,
      builder: (context, surface) => const CaptionField(),
    ),
    pickEntity: (request) => pickSticker(request.context),
    textPanel: emojiPanel, // an EditTextPanel: your emoji, for a text
  ),
);

EditSurface(controller: surface, skin: const EditorSkin());
```

`surface.back()` goes one level back and `surface.ended` tells that the edit is
over. Dispose the surface first, then the session. A look of your own is an
`EditSkin`, with one `EditModePanel` per mode; override `panelOf` to change one.

`EditorLook()` lies as on a phone, and in a window wider than 800 has the tools
in a column beside the picture; a window may be resized in the middle of an
edit. `EditorLook.$Desktop` has bars that float over the window at every width,
over the page behind it, blurred. `EditorLook.forEnvironment` is the one for the
platform, and what `MediaEditor.open` shows without a look of yours. Escape
goes one level back; where the platform shows undo for the whole edit, Ctrl+Z
(Cmd+Z on Apple systems) and its redo work too. On a desktop Enter keeps what a
tool did, Delete, Ctrl+D and Ctrl+S work on what is selected, and Ctrl+V asks
`EditSlots.paste`: the editor does not read the clipboard.

Everything that is seen is a value. Take a preset and change what you need:

```dart
import 'package:flutter/services.dart';
import 'package:mpx_editor/mpx_editor.dart';

// The colour of the page shows through; buttons do nothing under a pointer.
const look = EditorLook();
final skin = EditorSkin(
  look.copyWith(
    tokens: look.tokens.copyWith(background: const Color(0xCC101010)),
    press: look.press.copyWith(hoverFill: const Color(0x00000000)),
  ),
);

// Enter does nothing, and Ctrl+E mirrors.
EditPolicy change(EditPolicy preset) => preset.copyWith(
  shortcuts: {
    ...preset.shortcuts,
    EditShortcut.done: const [],
    EditShortcut.flip: const [EditKeys.command(LogicalKeyboardKey.keyE)],
  },
);
```

How a press looks is yours too. `EditorPressTokens` has its colours, shapes and
ripple; with a `builder` every button, menu and sheet of the editor shows your
app's own effect:

```dart
import 'package:flutter/widgets.dart';
import 'package:mpx_editor/mpx_editor.dart';

EditorLook pressed(
  EditorLook look,
  // Your button: the press shows in a circle of `radius`, or on all of the
  // child with `corners` when there is no radius.
  EditorPressBuilder ownPress,
) => look.copyWith(press: look.press.copyWith(builder: () => ownPress));
```

A value of the window, and a part of it that is yours:

```dart
import 'package:flutter/widgets.dart';
import 'package:mpx_editor/mpx_editor.dart';

class OwnSkin extends EditorSkin {
  const OwnSkin(super.look);

  // A plain plate in place of the blurred page.
  @override
  Widget buildBackdrop(BuildContext context) =>
      const ColoredBox(color: Color(0xE6101010));
}

const preset = EditorLook.$Desktop;
final skin = OwnSkin(
  preset.copyWith(
    tokens: preset.tokens.copyWith(
      window: preset.tokens.window.copyWith(barWidth: 520),
    ),
  ),
);
```

The host's half of pasting, and of a panel of stickers beside its button:

```dart
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

EditSlots slotsOf({
  required Future<(Uint8List, SourceSize)?> Function() readPhoto,
  required Future<EntityPick?> Function(BuildContext, Rect? button) openPanel,
}) => EditSlots(
  paste: (request) async => switch (await readPhoto()) {
    null => null,
    (final bytes, final size) => EntityPick.photo(
      asset: request.addPhoto(bytes, extension: 'png'),
      size: size,
    ),
  },
  pickEntity: (request) => openPanel(request.context, request.anchor),
);
```

`EditorLook.form` holds the parts in one form whatever the width is.

A second way to finish the edit, beside the button that does, is an
`EditorEndSlot`. Each form has its own place for it: outside of that button on a
phone and in the column, on the bar in a window.

```dart
import 'package:mpx_editor/mpx_editor.dart';

const look = EditorLook.$Desktop;
final skin = EditorSkin(
  look,
  EditorEndSlot(
    (context, surface) => EditorWindowGlyph(
      glyph: look.glyphs.done,
      label: 'Save a copy',
      look: look,
      onPressed: surface.done,
    ),
  ),
);
```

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

One tool alone needs no editor around it: the view, a button of yours, and a
file at the end:

```dart
final preview = await EditPreview.load(EditSource.file(path), maxSide: 1600);

// In a build:
CropView(controller: crop, preview: preview);
TextButton(onPressed: crop.turn, child: const Text('Turn'));

// When the user is done:
final still = await EditRender.still(
  source: EditSource.file(path),
  recipe: EditRecipe(
    source: RecipeSource(preview.sourceSize),
    geometry: crop.value.geometry,
  ),
  output: const OutputSpec(maxSide: 800),
  encoder: const PlatformPixelEncoder(),
  outputPath: '${directory.path}/avatar.jpg',
);
```

[`example/`](example/lib/crop_page.dart) runs this page.

The colour tools work the same way. Draw what `shown` says and the picture
follows every move of a slider:

```dart
final adjust = AdjustController(part: preview.recipe.adjust);
adjust.addListener(() {
  preview.recipe = preview.recipe.withAdjust(adjust.value.shown);
});
adjust.setValue(AdjustTool.contrast, 0.3);
```

The paint is a tool of the canvas, so there one finger draws
and two zoom:

```dart
final paint = PaintController(source: const MediaDimensions(4000, 3000));
paint
  ..setBrush(PaintBrush.marker)
  ..setSize(0.6)
  ..addShape(PaintShapeKind.arrow)
  ..addEventListener((event) {
    if (event case PaintEvent$Step(:final paint)) history.add(paint);
  });
final painted = paint.value.paint;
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
  entityPicture: (key, maxSide) async =>
      HostPicture.still(await stickerImage(key.value, maxSide)),
);
```

Content that moves is a duration, a rate and a picture at a time. Pick it with
`animated: true`; the editor plays it and the result moves too:

```dart
HostPicture.animated(
  duration: sticker.duration,
  frameRate: sticker.frameRate,
  frameAt: (time, maxSide) => sticker.frameAt(time, maxSide),
  onDispose: sticker.close,
);

// Later, beside result.recipe and result.overlay:
final edits = PreparationEdits(
  directory: directory.path,
  recipe: result.recipe,
  settings: result.settings,
  overlay: result.overlay,
  motion: result.motion, // becomesVideo: a photo goes as a short video
);
```

A sticker that moves (`EditScenario.sticker`) goes as an animation with
transparency when the editor is given an encoder for one. Without it the sticker
is a still of the first frame.

```dart
final result = await MediaEditor.open(
  context,
  item: item,
  scenario: EditScenario.sticker,
  files: files,
  encoder: const PlatformPixelEncoder(), // package:mpx_capture
  animationEncoder: SoftwareAnimationEncoder(), // package:mpx_video_decoder
);
switch (result?.kind) {
  case EditResultKind.animation: // result.animationFile, a WebM
  case EditResultKind.still: // result.stillFile
  case EditResultKind.video || null:
}
```

The host's emoji go into a text too, each as one character. `insert` puts one
at the caret or over the selection, and it moves when the host's answer for its
key does:

```dart
entities.insert('\u{1F986}', picture: const HostContentKey('emoji/7'));
entities.deleteBack();
```

A panel that has the keyboard's place while a text is typed is an
`EditTextPanel` in `EditSlots.textPanel`. The surface opens and closes it, and
keeps clear of it or the keyboard, whichever is higher.

A text is typed where it stands: lay `EntityTextField` over the canvas and
show `entities.value.partUnderEdit` in the preview. While it is empty it shows
`entities.textHint`, with the frame around that.

```dart
EditCanvas(
  controller: canvas,
  preview: preview,
  overlay: EntityTextField(controller: entities, pictures: preview.pictures),
)
```

Typefaces of your own go to `EntitiesPolicy.typefaces` and to
`RenderContent.typefaces`; an `EditSession` passes them on by itself. The full
editor takes them through `EditPolicy.entities`. The system's handwriting on
Android and on Apple's systems has Latin letters only, and a text in another
script falls back to the usual font: ship a font for the scripts you need.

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

`VideoEditPolicy.$Desktop` is for a mouse: a press beside the handles moves the
kept part, the play handle chooses the cover, and the quality steps are always
there. In an editor, give one with `EditPolicy.video`:

```dart
import 'package:flutter/widgets.dart';
import 'package:mpx_editor/mpx_editor.dart';

// The cover stays where it was when the play handle moves.
EditPolicy change(EditPolicy preset) => preset.copyWith(
  video: () => VideoEditPolicy.$Desktop.copyWith(coversByHead: false),
);

// A wider timeline, and a cover that flies slower.
const look = EditorLook.$Desktop;
final skin = EditorSkin(
  look.copyWith(
    tokens: look.tokens.copyWith(
      window: look.tokens.window.copyWith(
        video: look.tokens.window.video.copyWith(barWidth: 560),
      ),
    ),
    motion: look.motion.copyWith(
      cover: look.motion.cover.copyWith(
        flight: const Duration(milliseconds: 600),
      ),
    ),
  ),
);
```

`EditorSkin.buildVideoControls` is the view of it, for any page. A timeline of
your own calls `layout` with the place of its strip, draws `strip` and the
handles at `xOf`, and passes pointers on.

`EditCanvas` shows the video under the paint, cropped and with its colours. A
session does this by itself; on a screen of your own:

```dart
// A surface with an effect chain, or colours do not show.
final surface = PlayerVideoSurface(pool: pool, key: key, effects: true);
final preview = EditPreview.video(surface, recipe: recipe, maxSide: 2560);

EditCanvas(controller: canvas, preview: preview);
surface.play(); // or pause, or seek: the preview follows
```

An object is cut out with a tap, or by hand where the device has no model:

```dart
final segmenter = PlatformSubjectSegmenter(); // package:mpx_segmentation

// In the editor: a slot. EditScenario.sticker has the tool on phones; turn it
// on elsewhere with EditPolicy.turnedOn.
final slots = EditSlots(segmenter: segmenter);

// On a screen of your own, over a session:
session.enter(EditTool.cutout);
session.cutout.look(segmenter); // value.offer says what came of it
session.cutout.startPick(); // a tap on the canvas cuts out
session.cutout
  ..setBrush(MaskMode.erase)
  ..toggleOutline();
```

`EditSession` joins the tools into one edit with one undo, and makes the files:

```dart
final files = EditFiles.directory('${support.path}/edits');
final session = EditSession(
  item: EditItem.photo(EditSource.file(path)),
  brief: const EditBrief(tools: {EditTool.frame, EditTool.adjust}),
  files: files,
  encoder: const PlatformPixelEncoder(), // package:mpx_capture
  saved: draft.edit, // EditResult.encoded of the last time, or null
);
await session.loaded;

session
  ..enter(EditTool.adjust)
  ..adjust.setValue(AdjustTool.contrast, 0.3)
  ..acceptTool() // cancelTool() goes back to where it was entered
  ..undo()
  ..redo()
  ..done(); // false while a gesture runs

final result = await session.result; // null: nothing changed, or discarded
session.dispose();
```

`session.value` says what the buttons may do, `session.recipe` is the edit as
it changes, and `session.preview` draws it. Store `result.encoded`,
`result.settings` and the names in `result.files`. The files are yours from
then on: delete `old.files.difference(result.files)` when a result replaces an
old one, and at start call `files.sweep(keep: ...)` with every name you still
store.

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
- `CropView`: the picture under its frame, with handles, grid and dim, for
  fingers, a mouse and a trackpad; `CropFrameTokens` for the look. The frame's
  shape is a hint; `OutputSpec.clip` cuts the file to one
- `EditCanvas`: the result with pinch, trackpad and wheel zoom, and one tool at
  a time worked on it (`CanvasTool`)
- `AdjustController`: enhance, exposure, contrast, saturation, warmth, fade,
  highlights, shadows, vignette, grain, sharpen, skin, tints, a regional blur
  and tone curves, with compare and reset and an `AdjustPolicy` preset per
  platform; `AdjustCanvas` takes the fingers on the picture. Skin needs a
  face: set `hasFace` from your detector. A video has no enhance, grain,
  sharpen, skin or blur
- `PaintController`: pen, arrow, marker, neon, eraser and, for a photo, blur,
  each with its own colour and size; a stylus's pressure; shapes with handles.
  `PaintPolicy` presets say per platform what a hand can do besides: rest to
  fill, or to turn a drawn figure into a shape, Shift for a straight line,
  snapping, copies, shapes drawn from corner to corner
- Colours for every tool: `ColorPalette` with `ColorLine` (presets and the last
  ones made), `ColorPickerSheet` (table, spectrum, sliders, opacity), and
  `Eyedropper` over `EditCanvas.samplesOf`. An `EditorMemory` keeps them
- `EditorSheet` and `EditorPress`, for surfaces of your own in the editor's look
- `EntitiesController`: move, scale and turn with one or two fingers, a
  trackpad or handles, snapping, a menu, texts in place, with
  `EntitiesPolicy` presets per platform
- Texts in four styles with a frame around their lines, six typefaces of the
  system's fonts or your own (`EntityTypefaces`), and your pictures among the
  letters
- `EntityTextField`: the text under edit on the canvas, with its lines broken
  as in the result
- `CutoutController`: a tapped object cut out with your `SubjectSegmenter`,
  erase and restore by hand with or without one, a white outline, and
  `CutoutPolicy` presets per platform; `CutoutScenePainter` lights the objects
- `EditRender.still(maxBytes:)` holds a file to a limit: first the quality (in a
  PNG the colours) gives way, then the size
- `VideoEditController`: trim with three handles, a strip that zooms in,
  playback inside the trim, mute, quality steps, cover and avatar still, and
  the size of the result against an upload limit
- `EditSession`: opens a photo or a video with its saved edit, one history over
  all tools, cancel per tool, a result with every file it owns; finishing can
  be taken back and leaves no file when it fails
- `MediaEditor.open`: the editor in a route, one at a time per navigator
- `EditSurface`: the editor as a widget, with the host's slots, its own prompts
  and notices, and a guarded way between tools; `EditSkin` is what draws it
- `EditEntryRow`: the row of tools for a page of the host's that shows a photo
  with no edit open
- `EditorLook` with its tokens, words, signs and motion, presets and `copyWith`;
  the signs are of the Material icon font, so an app has
  `uses-material-design: true`

Not there: editing videos on Windows, Linux and the web. There is no player and
no encoder for them, so `VideoEditPolicy.forEnvironment` is null.

## Docs

- [Spec](../../docs/spec.md)
- [Package topology (ADR 0001)](../../docs/adr/0001-package-topology.md)
- [Media editor (ADR 0014)](../../docs/adr/0014-media-editor.md)
