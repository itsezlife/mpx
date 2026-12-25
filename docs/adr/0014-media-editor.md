# ADR 0014: Media editor

A host lets the user change a photo or a video before using it. The edit is
an **edit recipe**: an immutable value over the untouched original, never a
chain of baked files. The editor is cut into layers (values, engines,
render, session, shell, skin) so a host takes one tool, its own screen over
the headless parts, or the full editor with a scenario. Flutter draws every
still and every preview; a video is exported and played through native
effect chains.

**Status**: Accepted (decided with the maintainer 2026-12-24)
**Relates to**: 0001, 0003, 0004, 0006, 0007, 0011, 0012

## Context

Hosts need to edit a photo or a video before using it, some of them only one
tool. Nothing in mpx edits pixels; the plumbing around an editor exists
(preparation, the asset cache by key, the capture transcoder, the player, the
picker's viewer).

## Decision

1. **An edit recipe over the untouched original.** An immutable value of six
   closed parts (geometry, adjust, paint, entities, cutout, video) in source
   space, canonical at construction, with a versioned codec. Fixed order:
   adjust, paint, entities, cutout mask and outline, geometry. Export
   settings and the output spec travel beside it, not in it.
2. **Staged pipeline.** Flutter draws stills and every preview. Video export
   and playback use native effect chains (Media3; a custom video compositor
   on Apple). Paint and static entities reach a video as overlay images
   Flutter renders, below and above what moves (ADR 0007). Paused, Flutter draws the adjusted frame.
3. **Six layers**, dependencies pointing down only: values (`mpx_core`),
   engines, render, session, shell, skin (`mpx_editor`). Engines are headless
   and know one recipe part.
4. **Three host shapes are the public contract**: one tool alone; a host's
   screen over the session and canvas; the full editor with a scenario.
5. **Scenarios and per-platform behaviour are data**: const scenario values
   and policy presets. A tool cell has two layers: *can* (what the engine
   does on that platform) and *default* (the platform preset). A host moves
   only inside *can*.
6. **One preset look**; a skin uses only public seams.
7. **Host content is opaque**: entities carry a host key; pictures, the face
   detector, segmentation and the files directory come through seams.

Packages and edges are in ADR 0001 (the media editor amendment).

### Seams in `mpx_core`

| Seam | Implemented by | Rules |
| --- | --- | --- |
| `PreparationInput.edits` (`PreparationEdits`) | `mpx_capture` | The recipe, the overlay image, the still its thumbnail is made from, the export settings and their directory. Edits are applied whole or the item fails with `unsupportedEdits`. An edited input is stored as version 2, so an older build refuses it instead of sending the original; its digest joins the reuse key. |
| `VideoExcerpts` | `mpx_capture` | A range of a video as its export would make it, for looking at. Gives way to every export; released, it leaves no file. |
| `PixelEncoder` | `mpx_capture` | Premultiplied RGBA in, JPEG / PNG always, WebP where there is an encoder; the caller falls back to PNG. |
| `VideoSurface` | `mpx_ui` over the player | Always loops inside a range; whoever made it releases it, never the editor. `standingAt` is the frame its picture stands on, until it has another. |
| `VideoFrameReader` | `mpx_player` | An exact or a nearby frame, upright, without effects, answered in order. |
| `VideoEffectChain` | `mpx_player` | In place for the player's life, only its value changes; `AdjustSupport` says what it draws; a paused picture need not follow, but no later frame has an older value. |
| `AnimationEncoder` | `mpx_video_decoder`, in an optional library | The frames of a loop file in, a WebM with alpha held to a limit of bytes out. Not there is no error (`isAvailable`): the result is a still. |
| `SubjectSegmenter` | `mpx_segmentation`, or a host | One mask within its bounds per subject; no subject is an empty result. |

The transcode plan is not here: `mpx_capture` builds it from the edits
(`TranscodePlan`, ADR 0007). Its arithmetic is: `VideoOutput` in `mpx_core`
says how large and how long the result is, whether samples are copied and
about how many bytes it takes, and both the plan and the editor's estimate are
read off it.

### Provisional

These rest on a device check at the head of the stage that needs them, each
with a fallback: a free wheel angle on video (quarter turns only), HDR
sources (no effects, or refused with feedback), the sample copy path (always
re-encode when trimmed), the paused frame's match with the player on Android
(a one-frame nudge; on Apple it holds, below), WebP with alpha (PNG; held in
Chrome, Apple writes none), and the frame
asset of an animated entity (held, below).

## Settled in implementation

- **Folders of `mpx_editor`**, bottom up: `policy`, `text`, `canvas` and
  `stroke`; `surface` (the sheet, the button); `color` (palette, picker,
  eyedropper, for every tool); the engines `crop`, `adjust`, `paint`, `entities`, `cutout`, `video`; `render`;
  `session`; `shell`; `skin`. A folder imports only the layers under its own;
  an engine imports no widgets, so its view on the canvas lives in `render`.
  The package's structure test holds this.
- **`policy` lies under the engines.** It holds the tool ids, the tool table's
  types and `EditEnvironment` (platform, live width class, live input class).
  The session names tools and each engine picks its own policy preset by the
  environment, so neither may need the shell. The scenarios and `EditPolicy`,
  the shell's own behaviour, are in `shell`.
- **`CanvasTool`, in `canvas` under the engines, is what an engine meets to be
  worked by hand**; `EditCanvas` in `render` drives it. A pointer, a
  trackpad's gesture and a scroll are offered to the tool first. A second
  finger the tool does not take cancels its first one and moves the picture.
  A tool that places the picture itself (the crop) keeps every gesture. The
  look of what a tool draws over the picture stays in `render`.
- ***Can* is two values**: a scenario's row and `EditReach`, what the engines
  do per platform and kind of source. A host's scenario is read through the
  same reach. `EditStage.landed` says how far the video work has come
  (`videoColour`, the last one); a milestone that completes a stage moves it.
- **No regional blur on video on any platform**, although the iOS reference's
  row names it: the video chain has no second pass.
- **No enhance on video on any platform.** The references learn its table from
  every frame. A prototype in the Metal pass did the same within 0.4 of 255 of
  `EnhanceReference`. It did not slow an export measurably. The picture is why:
  a still background moved by up to 2.1 of 255 from one frame to the next, and
  by 17 in all, while a bright object crossed its tile, and a plain wall pulsed
  at every key frame, by up to 1.5 where the source moved by 0.3. Smoothing the
  table over time would make a frame depend on those before it, so a paused or
  sought frame would no longer be the one that is played or sent. One table for
  a whole video has none of this, but needs a pass over the video first; it was
  not built. A recipe that has enhance keeps it: a video's preview leaves it
  out, and the export refuses it (`unsupportedEdits`).
- **`EditorTextRoot` is a copy of `MpxTextRoot`.** The editor cannot import
  `mpx_ui`, and the core has no surface of its own to keep a root for.
- **The player-backed surface shares the pool's player** (`PlayerVideoSurface`
  in `mpx_ui`): a video goes on in the editor where the viewer had it, and
  the pool stays the one sound owner. A range loops by a timer aimed at its
  end, so a frame or two past the end can show; it turns round 60 ms before
  the video's own end, where the pass would end and the sound owner give the
  platform's sound away. It has no edge to `mpx_editor`.
- **Four steps joined `CompressionPreset` for the editor on Android**
  (`side480` to `side1920`), as the reference's editor uses other sides and
  bitrates than its picker's default. Their bitrate follows the short side.
  Preparation policies offer what they did before.
- **One step keeps the source's size.** The reference offers one step up to a
  long side of 640 and then does not scale; the ladder picks the first step
  that holds the source.
- **A playhead resting on a trim handle yields it from the end outwards**, where
  the handle is drawn; the reference gives the play handle there.
- **The editor remembers through `EditorMemory`**, in `mpx_editor`'s `policy`,
  so that any engine may use it.
- **The render is a fixed list of steps** (`mpx_editor`'s `render/steps`), one
  file per tool, each drawing the picture below it with its own part applied.
  The preview and the still run the same list over the same source space at
  different sizes. A step that needs a file, a host's picture or a read-back
  gets ready first and shows its last state meanwhile; the last value asked
  for is never dropped. An edit that cannot be drawn fails the still.
- **One source for the colour formulas, in `mpx_core`.** `ToneValues` turns the
  stored values into the numbers every shader takes, and `ToneReference`
  (`testing.dart`) is the formulas in Dart. The Flutter shader is held to it
  within 1 of 255 per pixel; the native ones are tested against the same.
- **One OpenGL ES program for Android's export and player, in `mpx_core`**
  (`assets/mpx/tone.frag`, `ToneProgram`). The core has no media library, so
  the program knows only OpenGL and each package wraps it in Media3's effect
  itself, a few lines twice. It is GLSL ES 1.00, because Media3 falls back to
  an OpenGL ES 2 context. Its functions are the photo shader's, word for word,
  held so by a test; where a desktop OpenGL ES library is found, another test
  runs it against `ToneReference` within 1 of 255. That says nothing of a
  phone's own compiler and precision.
- **One Metal pass for Apple's export and player, in `mpx_core` too**
  (`MpxVideoCompositor`). Both are held to the formulas over whole upright
  frames on a Mac and the iOS simulator: the player within 0.1 of 255, an
  export within 2 with the encoder's own loss in it, so no per-pixel tool had
  to become photo-only.
- **Where the formulas leave the Android reference**: a tool is skipped at its
  default, not under 0.005 of its uniform, which silently drops grain below
  12 of 100; black stays black under shadows and highlights (a division by
  zero there); warmth and grain clamp before the vignette's power; and grain
  hashes with whole numbers instead of a sine, which gives other noise on
  every GPU.
- **Grain is a size of the original** (2.3 pixels at no more than 2560 on the
  longer side), not of what is drawn, so the preview shows the result's.
- **The curves are a table of 256 by 2**, not one row with a curve in the
  alpha: a table that is not opaque is premultiplied on its way to the GPU.
- **Kernels are measured in pixels of the original**, at no more than 2560 on
  the longer side, as grain is. A reduced preview sharpens less, by the square
  of its scale, which is what the reduced still shows. A wide blur runs on a
  halved copy (`PictureBlur`), which any step may use.
- **What enhance learns comes a moment after the picture changes**, as it is
  read back from a copy of at most 512; until then the table before it serves.
  Only skin lies under it, so no other slider reads anything again.
- **Where the blur and the curves leave the references on the canvas**: a band
  turns by as much as the finger goes round its centre, not by a rate per
  distance; and a tone follows the finger all the way, where the references
  cut each move to two hundredths, which depends on how often a screen reports.
- **Skin is offered by a flag**, `AdjustController.hasFace`: no package finds
  faces, so a host's detector, wired by the shell, sets it.
- **Fragment shaders may follow one another on a canvas.** The crash of two
  image shaders below does not reach them (tried on macOS in profile, with Skia
  and Impeller): each draw has numbers of its own, which end the comparison.
- **The editor's shaders are declared by the package's own name** in its
  pubspec (`packages/mpx_editor/shaders/…`), so one key works in an app and in
  the package's tests. Smooth sampling in a shader needs Flutter 3.41.
  Flutter bundles no shaders of a dev dependency: an app that only tests with
  the editor still declares it as a regular one.
- **A paused video is covered by its frame, by one rule** (`EditPreview$Video`):
  the frame read is on top exactly while the surface stands on that same frame.
  Play, pause and seek are not told apart, so no order of quick taps is a case
  of its own, and no timer guesses when a player is ready.
  - Paint and entities are one picture over whichever is below; a stroke is not
    made again at a pause.
  - A video whose colours never changed is the surface alone. The frame is read
    all the same, for the first move of a slider.
  - The frame is sampled as a texture is (bilinear). With the mipmaps a photo
    has, a 1080p frame on a small canvas was 1 of 255 off and visibly softer.
  - Measured on a Mac in every Flutter frame, with frames that name themselves
    (`paused_frame_test.dart`): plain, turned and HLG, through pause, play,
    seeks and quick taps, no picture was of an earlier frame and none more than
    0.06 of 255 from its colours. The fallback was not needed on Apple.
- **A video on a picker's page has one session for as long as the page shows
  it** (`PickerVideoDesk` in `mpx_ui`). The quick controls and the tools share
  it, over the viewer's own player, so nothing starts anew when one opens.
  - There is no Done for the quick controls. The files are made a moment after
    the last change, and when the page goes, by `EditSession.save`; a step that
    is not accepted is never in them.
  - A later undo may bring back a file of an earlier result, so such files are
    deleted only when the session is over.
  - The viewer asks one seam (`ViewerVideoHost`) whether its own loop, seek bar
    and play button hold now. An unedited video plays by the viewer's rules.
  - The viewer's player gets an effect chain from the start only where a tool
    changes colours: asking for one later makes the player anew.
- **What moves comes from the host as pictures, never as a format.** The
  picture slot answers with a `HostPicture`: a still, or a duration, a rate and
  a picture at a time. The editor plays it on the canvas's one ticker, at 30 a
  second and 512 pixels at most, and rests with nothing in view or with
  reduced motion. Over a video its clock is the video's, from the trimmed
  start, as in the export: a loop stands when the video does.
- **An emoji of the host's in a text is a picture of the recipe's range, with
  no word on whether it moves**: the host's answer says so. In the field each
  picture has a private-use character of its own, so deleting, selecting and
  the field's own undo carry it along; a copy leaves as the letters it stands
  for. In an export the letters are a still and the emoji are loops at their
  characters' boxes. A frame never goes above its own emoji: a framed text over
  something that moves costs the order (`MotionLoss.order`), a plain one does
  not.
- **The host's emoji panel is a slot** (`EditTextPanel`). The surface decides
  when it opens and closes and keeps clear of the higher of panel and keyboard;
  the panel holds its height until the keyboard is there. The text keeps its
  focus and caret, and only the on-screen keyboard goes.
- **Loops are beside the recipe, not in it** (`EditResult.motion`,
  `PreparationEdits.motion`). Done writes one file per content, at the size of
  its largest use on the output. The recipe keeps only the host's key, so a
  re-edit plays again. The file (`FrameLoopFile` in `mpx_core`) is a head and
  the frames, premultiplied RGBA, each packed on its own as a raw LZ4 block: a
  native chain reads any frame without the ones before it and without a
  library. The head is written last and the file renamed into place, so a
  half-written one is never taken for a loop.
- **One split of the order.** An export has the picture with what lies below,
  the loops, and one image above. Where stills and loops alternate and overlap,
  the split that turns the fewest pairs around is taken, and the result says so
  (`MotionLoss.order`).
- **A photo with something that moves becomes a video without sound**, as long
  as the shortest time in which all loops begin again, one second at least and
  the platform's cap at most (3 s; 6 s on Apple). Its picture is drawn by
  Flutter before the geometry, which the chain applies as for a video. The
  still is made as well.
- **The limit of bytes is one value and one class**: `MotionPolicy.maxBytes`
  (100 MB for an edit) and `LoopBudget`, which makes only the heavy loops
  smaller.
- **Where no native chain takes loops (web, Windows, Linux), for a result with
  alpha, for a cutout and for a wallpaper, everything stands still** at its
  first frame, in the editor as in the result (`MotionLoss.still`).
- **A chosen quality is shown by an excerpt over the original**
  (`VideoQualityPreview`). A range of `VideoEditPolicy.previewLength` from where
  the video stands is exported with the plan of the whole (`VideoExcerpts`), and
  its picture is drawn in place of the original's. The original stays the
  master: it has the sound, the playhead and the controls and plays on beneath,
  so to end the preview is only to show it again. Swapping the source of the one
  player instead would lose its place and its buffer both ways.
  - The excerpt is shown only once it stands on the original's frame, or plays
    within half a frame to a frame of it. How long its player takes to start is
    learnt from each attempt, and is counted only once it moved. After five
    attempts a tenth of a second beside it will do, for a player whose starts
    differ by more than a frame is never closer, and showing nothing says that
    the choice changed nothing. It is given up after 6 s.
  - Where the steps are opened and closed (phones), the original plays
    round the range from the choice on, so the excerpt stays for as long as the
    steps are open, as in the reference. Where they are always at hand
    (desktops) it plays on past a part, and the excerpt goes there: nobody
    closes the steps, and the rest of the video would never come.
  - A photo's HD / SD changes the sign only. The reference shows its picture
    in the chosen quality on no platform.
  - It is made when the files of the choice are (a quiet moment after the last
    tap), so a burst makes one. A failure is not told.
  - An editor without a page (`PickerEditor.open`) has it as well:
    `SessionQualityPreview` makes the files from the open session, and they go
    with the visit.
  - It is no preparation: it has a seam of its own, and gives way to every
    export (ADR 0007).
- **When the video plays is one table** (`VideoPlayback`, a value of
  `VideoEditPolicy`): what happened to what the video does. The controller of
  the video alone plays and pauses; the session and the surface only tell it
  what happened, so no tool's widget has a call of its own.
  - On Android playing wins: a tool starts a video the user had paused, and
    leaving touches nothing. On iOS a tool plays from the start of what is kept,
    silently, and the video stands afterwards. In a window there are no such
    tools: the video plays from the opening on, until the user pauses it.
  - The crop holds no still frame in any reference; only the choice of a cover
    does.
  - Android's own code means to be silent in a tool too, and undoes it at the
    player's next report. The sound is left as the mute button says.
  - The reference's window plays no sound at all. Ours has a mute button and
    plays it.
  - A tool closes the quality steps first where they are opened and closed, so
    the excerpt and the loop of its range are gone before the video plays.
- **A tool that is open when its page goes is a tool left without accepting**:
  its change is not kept, as with leaving it by its own button, and the user is
  told (`EditNotice$NotFinished` with `EditLeftOpen`).
- **A video this device plays and cannot encode is not edited**
  (`SourceVideo.isEncodable`): any change would fail once it is sent. The
  session refuses it as it opens (`VideoNotEncodable`), the user is told once,
  and the picker offers it no tools from then on. It is known only once the
  file was read, so the tools show until then.
- **The corners of a sticker are a setting, not a step**
  (`ExportSettings.cornerRadius`), as high quality is: the choices are
  `CropPolicy.cornerRadii`, the desktop's alone, and the first is what it opens
  with.
- **The geometry is not a step**: it moves the finished picture (`EditFrame`),
  and the crop view, hit tests and the still share that one map.
- **A still without alpha lies over white**, as an unedited still does when it
  is prepared. A source is decoded at the size the result shows it in, and at
  no more than 24 megapixels.
- **`stroke` lies under the engines**: a line of pointer samples and its
  outline, for the brushes and for a cut-out's mask strokes alike. An outline
  is cut into runs that all wind the same way and filled non-zero, so a stroke
  that crosses itself has no hole and no darker spot.
- **Finished strokes are images only in a picture drawn again and again.** The
  first draw is always strokes, so a still has each at its own size. The
  images hold all but the last item, are made while nothing changes, and
  leave checkpoints for undo; their size and number are policy (`PaintRaster`).
- **The blur brush uncovers one blurred copy of what lies under the paint**:
  the source with its adjustments, blurred by 1/80 of its longer side with the
  adjustments' own `PictureBlur`. The recipe keeps the mask alone, so the blur
  is made again from the picture at every size. It covers the paint under it
  and is not offered for a video, whose paint is one still overlay.
- **What a hand can do besides drawing is policy, as each reference has it.**
  Resting fills (Android, iOS) or turns a figure into a shape (Android); Shift
  draws straight (web); shapes snap (iOS), are copied (iOS, desktop, web) and
  are drawn from corner to corner (desktop, web with a pointer). The web's
  reference has no shapes, so ours there behave as the desktop's. The marker and
  the neon fill as one large dot of the pen, which needs no new recipe format.
- **The eyedropper reads a copy of the canvas over black**, taken when it opens
  (`EditCanvas.samplesOf`), not the source: paint and adjustments are in it.
- **An image is drawn over the picture with `RenderScope.paintImage` only.**
  Two image shaders in a row on one canvas crash Skia, on macOS for one, when
  an image came from `toImageSync`; the method keeps them apart.
- **The session takes an `EditBrief`, not a scenario**: `shell` lies above
  `session`. The shell resolves a scenario to a brief, and its undo scope to
  `EditSessionPolicy.undoCrossesTools`.
- **A tool's mark keeps the whole history as it was**, the steps that could be
  redone included. A cancelled tool is then as if never entered, also where
  undo went past the mark. The tools of one screen (`EditMode`) share a mark.
- **History has no bound by default.** A thousand strokes with their thousand
  steps took about 10 MB; `historyDepth` bounds it.
- **Every attempt to finish has file names of its own.** An encoder that was
  taken back still writes its file to the end; the session deletes that file
  when it arrives, and it cannot be the next attempt's.
- **A new asset stays in memory until Done**, so a discarded edit has nothing
  to clean up. The files of an earlier result are only ever the host's to
  delete.
- **What a brief fixes is no change**: a fixed frame and a video's length limit
  are in the recipe from the start and in what has-changes is held against.
- **The field lays a text out in source pixels and is scaled to the screen.**
  Laid out at the screen's scale, 12 of 8000 texts with the system's fonts
  broke their lines elsewhere than the render, all with emoji, whose widths do
  not grow evenly with the font size. `EntityTextFormat` gives both sides the
  same style, strut, width, direction and language; the interface's text size
  and bold setting do not reach either.
- **The language of a text is the device's.** It picks the font of a Han
  letter, and a render has no app around it to ask.
- **A text's lines break inside its frame's sides in every style**, so another
  style moves no word: the letters have `maxWidth` less the frame's inset.
- **No typeface is shipped.** The six keys are families the systems have, so a
  recipe looks a little different on another platform; it stays on its device.
- **No WebP from Apple**: ImageIO writes none, so a sticker made there is a
  PNG. Windows and Linux encode JPEG and PNG in Dart.
- **Narrow is up to 800 logical pixels**, the web reference's own bound.
- **A wide window has the tools in a column** of 360 on the right, in every
  language, over an opaque plate; at rest the plate is gone and the picture has
  the whole surface. The row of tools stays on top, so one tool leads to another
  directly; undo, Cancel and Done are at the foot. A panel says that it fills
  the column (`fillsColumn`); one that does not stands at its top as it is.
- **A stroke is kept when the view changes under it**: what was drawn so far is
  a step, and the finger does nothing more until it is down again. A window that
  is resized would drop it otherwise. A null view still drops it.
- **Undo and redo have keys only where the surface offers undo for all**, and
  none while a text field has the focus: there they are the field's.
- **Segmentation answers by trying.** On Apple `prepare` runs the model once
  over a blank tile: the system version says the request exists, not that it
  computes (an iOS simulator has it and fails every run). That run also loads
  the model for the real one.
- **The Android model is fetched at the first `prepare`**, through Play
  services' module installer, which gives the progress. The manifest entry
  that fetches it at the app's install is the host's to add. A fetch that
  fell through stays *preparing*, so the caller's repeat tries again; no Play
  services is *unavailable*.
- **Every switch of the surface has two legs**: the bars leave, then the
  picture moves and the tool's controls arrive. No command but the ones the
  guard's table names is taken before both ended. The table is a test.
- **A mode is the unit of the surface, a tool the unit of the session.** Brush,
  shapes, text and stickers share one panel, one Cancel and one Done.
- **A frame the output fixes is the surface's home tool**: an avatar or a
  sticker rests in its crop, not in a plain picture, and returns there.
- **The canvas keeps the surface's full size**; regions are padding around the
  picture. So a layout, the keyboard or a host's bar never resizes the canvas.
- **The skin is a contract in `shell`** (`EditSkin`, `EditModePanel`), its
  preset in `skin`. A panel is one file and says itself whether it has
  anything to offer.
- **Popups are layers of the surface**, not routes, so nothing shows behind it.
  `EditorSheet` is a route over the editor and starts from `EditorTextRoot`
  too. A popup closes the keyboard, except one that changes the text being
  typed (`keepsKeyboard`).
- **One menu for the editor** (`EditorMenu`): entries are data, the form and the
  place are policy. A group opens inside of the menu, a second menu beside the
  first has no room on a phone; on a desktop it opens beside
  (`EditorMenuPolicy.opensBeside`). The entity's menu is open as long as the
  engine says, not a popup.
- **What differs on a desktop is a value, not a widget.** The form is a value of
  the look (`EditorLook.form`) and not a method to override: the panels hold the
  look alone, and an override in the skin would not reach them. Without one the
  live width decides. `EditorLook.forEnvironment` is the one place that asks for
  the platform: macOS, Windows and Linux have the window at every width.
- **A text that is not there yet looks as it will.** In the window the hint has
  the text's colour at .38 and its frame, and nothing dashed is around it, as in
  the reference. Phones have the white hint and the selection's frame. An empty
  text is measured, laid out and shown as one that says the hint
  (`EntitiesController.shown`), so the frame is around the hint and stays where
  it is when the same letters are typed.
- **The keyboard has one measure.** The surface reads the insets, takes the
  higher of the keyboard and the host's panel, and everything on a phone goes by
  that value frame by frame: the open tool's bar stays and is covered, its
  controls stand on the higher of the two, and `EditKeyboard` tells the panels.
  Android's reference times its bars (320 ms) as it is told only the last height;
  iOS binds them to the keyboard. Flutter is told each frame, so ours are bound on
  both, and nothing races the keyboard. Clear and Done take the place of undo at
  the top once half of the bar is covered, not when a text is typed: with a
  keyboard on the desk, or closed by the system, the bar has what is needed.
- **The start button is Clear on Android and Cancel on iOS**, as the reference
  has them: Clear takes the text away, Cancel has it say what it said before
  and takes a new one away. The word comes from the policy's answer
  (`EditTypingPolicy`), so the two cannot part.
- **A line without letters has no background**, a new last one neither: so do
  the phones and the desktop of the reference; only its web client covers it.
- **The desktop's numbers follow its reference** (thinnest line, blur, the size of
  a new sticker, signs, menus). Left as they are, with a reason: a handle is
  taken from 20 around, not 10, for it is easier to hit. Left because the value
  is one for all platforms and saved edits would look different: the marker's
  width and opacity, the arrow's head. Left because the preset is shared with
  phones: the first size and colour of a brush, and a new text's style and size.
- **Not there on a desktop**: several entities selected at once, and keys that
  change what a drag does beyond Shift, Ctrl and Cmd on a handle.
- **A host's second way to finish has a slot in the skin** (`EditorEndSlot`) and
  each form a place for it. A bar put beside the row by an override narrows the
  window's plate and stands outside of it.
- **The window's bars leave whole.** They go down two heights of the window and
  the next ones come from there, 100 ms each way, with no fade. A second bar has
  its place kept while there is one, so the picture stands when a tool comes.
- **What takes a place inside of a bar has the same two legs** (`EditorSwitch`):
  the brushes, a text's look, a video's stages, a button's sign. One of them is
  in the tree at any time, so two rows never lie over each other. The motion is
  a value of the look: a window's row moves as its bars do, a phone's fades and
  shifts, and nothing is there for a moment between.
- **A way between tools can be turned back** where the timing says so
  (`EditSwitchTiming.isInterruptible`). The leg that is under way goes on from
  the share it is at, for as much of its length as is left; the mode that
  leaves comes back without having been left. On phones and the web a command on
  the way is dropped, as before.
- **The backdrop blurs what is behind it live**, and fades by the alpha of its
  own filter: inside of a fading layer a blur has nothing behind it to read. So
  such a skin gives its opening share down (`EditOpening`), and the surface
  fades the rest. The dim under the blur is taken back in the filter's matrix.
- **The two legs of a switch have lengths of their own**, for the bars, the
  controls and the picture each. A part without a length is there as its leg
  begins, so a desktop's bars can change over a picture that stands.
- **Where the surface rests is asked once**, as the item opens: a session that
  changed its home on the way would leave a tool open. A page that is itself
  what an edit rests in (the picker's viewer) turns it off.
- **Keys are a map in the policy**, and the menus read their names from it: a
  key a host takes away is in no menu either.
- **A new cut starts the mask over.** The recipe draws strokes over the base
  mask, so a cut made after strokes drops them, in one step that undo takes
  back. So whatever lies over a cut was made after it, and undo reaches the
  strokes before the cut without an order of its own.
- **The mask is a file of the recipe, softened once.** A model's edge is blurred
  (and on iOS and desktop drawn together again) when the object is picked, not
  at each draw. It is as large as the preview, in memory until Done.
- **The segmenter runs once per session**, on the untouched preview, and is
  asked again every two seconds while its model comes. Nothing found, a run that
  fails and no segmenter are one case to the user: the mask is worked by hand. A
  picture that has transparency counts as cut out and is not looked at.
- **The outline is a dilation**, 40/1080 of the result's shorter side at the
  widest, in passes with rings that halve, on the GPU. It follows the paint, the
  entities and every stroke, needs no traced path, and ends at the picture's
  edge. The contours that glow while an object is picked are traced; they are for
  the eye only.
- **A still over its bytes loses quality, then size.** A PNG has no quality, so
  its colours get fewer values a channel, down to 6, with the alpha whole. The
  side goes last, because who takes a sticker may insist on it. Tries are in
  memory, so no file over the limit is ever written.

### The animated sticker

- **A photo with something that moves over it goes as an animation where the
  scenario says so** (`EditLimits.photoAnimates`, the sticker's) and the session
  has an `AnimationEncoder` that is available. All that is on the photo is drawn
  for every frame, at the output's size, into the file of frames an overlay loop
  uses, and that is encoded. So it moves also under a cutout, and where nothing
  can be laid over a video, on a desktop.
- **Without an encoder it is a still of the first frame**, and the result and
  the notice say so. The same when the encoding fails or cannot come under the
  limit. A frame the host fails to give fails the edit, as it does a video's.
- **The result says its kind** (`EditResult.kind`), and always has the still
  beside the animation.
- **WebM with VP9 and an alpha channel of its own**, up to 512 pixels, 0.8 to 3
  seconds, 30 frames a second, 255 KB. The quality gives way to the limit, in at
  most four passes over all frames, the last at the worst quality. A pass over
  the limit is given up and its size estimated.
- **The encoder is software, in a library of its own** (ADR 0003). The
  platforms' own do not write VP9 with alpha.
- **Measured on a Mac**, six pictures of 3 seconds: 4 to 8 seconds each, 75 to 97
  percent of the limit used. The alpha at the edges was off by up to 6 of 255 in
  four of them and by 12 in the two busiest. No phone was measured; expect
  several times longer.

### In the picker's viewer

- **A visit to a tool is a session of its own.** `PickerEditor` (`mpx_ui`)
  opens the untouched original with the item's last recipe when a tool is
  tapped, and leaving the tool finishes it. Outside a tool the page shows real
  files, so paging, the grid and a send button need not know of an open edit.
  The price: an undo does not reach back past the visit, and paging waits for
  the still to be written.
- **The picture changes hands without a cross-fade.** The surface lies over the
  viewer's page with the same place, size and ground, and goes only once the
  page has the new picture decoded and has drawn it. Measured on macOS over
  every frame: at most 0.4 points apart while the picture rests, a wide and a
  tall photo, edited or not.
- **An edited still has a key of its own** (`EditedKeys`) named by its file, so
  no cache holds an old one. It is the shown picture only: the selection keeps
  the item's key.
- **The page is held, not disabled.** `ViewerController.hold` ends paging, the
  dismiss and the zoom, and sends what would close the viewer to the editor.
  It is refused while the page moves, which is also the guard against a tap
  into a swipe.
- **An edit that could not be finished stays open** with the editor's own row,
  so the user tries again or discards it.

## Rejected

| Alternative | Why not |
| --- | --- |
| One Flutter renderer for video export | Frame transport cost, foreground only |
| Native renderers for stills | Three to five renderers of one recipe |
| Files baked per tool as the saved form | No re-edit; the order is fixed by the user's clicks |
| Native sticker decoders inside the video chain | The host key stops being opaque |
| The loops as assets of the recipe | They depend on the output's size and length, and a re-edit asks the host anew |
| A video or a WebP per loop | Lossy, or no decoder with alpha on every platform; a decoder more in the chain |
| A sticker from the platform's encoders | Apple has none for VP9; Android's differs by device and takes no alpha |
| An animated WebP, or HEVC with alpha, as the sticker | Not the form who takes a video sticker expects |
| Flutter redraws every output frame of the moving layer | Frames of the whole output size, for its whole length |
| One more overlay image per change in the order | As many images of the output's size as the user has stickers |

## Consequences

- Two new packages, `mpx_editor` and `mpx_segmentation` (ADR 0001).
- Three shader wrappers of one formula set (Flutter, OpenGL ES, Metal) must
  be kept in parity by tests.
- A recipe is device-local and short-lived; it is not a wire format.
- Weak devices were not measured; heavy places are bounded by policy values
  per device class.

## Provenance

chat_scroll_view's media editor planning tickets and their two prototypes
(the paint layer; native video effects on a flagship Android phone and a
Mac). No iPhone was measured when this was accepted.
