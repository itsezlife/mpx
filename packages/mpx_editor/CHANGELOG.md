# Changelog

## Unreleased

- `EditPolicy.entities`: the full editor takes a host's `EntitiesPolicy`, its
  typefaces among it. They could be given to a session alone.
- On phones the video stands as the quality steps open and as another one is
  chosen, under a spinner, until its picture is there in that quality. The step
  it has is shown at once, not only a new one. On Android it then waits to be
  played, on iOS it plays by itself without a sound; it stands once the steps
  close. It played on, and its picture seldom changed.
- Once the chosen quality shows, the original does not come back in between.
- The frame the video stands on is seen in the chosen quality first, in a
  fraction of the time the excerpt takes; told to play on it, the video plays
  once the excerpt is there. A step seen before is not made again while the
  steps are open, and a video that stands elsewhere is seen from there.
  `VideoEditPolicy.previewsStill` turns it off,
  `QualityPreviewPhase.still` and `EditCanvas.still` are the frame.
- `VideoPlaybackEvent.qualityChosen`, `qualityShown` and `qualityClosed`: that
  behaviour, per platform. `VideoEditPhase$ChoosingQuality.isWaiting` says that
  the picture is on its way, and `VideoEditController.togglePlay` does nothing
  meanwhile. `VideoEditController.waitForQuality` is for a preview of your own.
- A paused video on a phone has a play button in an editor of its own, not only
  in a window.
- On a phone the keyboard comes over the bar with Cancel, the tabs and Done,
  which fades under it, and the look of the text stands right on the keyboard.
  The bar rode on top of it. Undo and the rest at the top make way for Clear and
  Done, and come back as the keyboard goes; the picture no longer jumps by their
  height.
- On phones the system's back keeps the text that is typed. It dropped it.
  `EditPolicy.typing` (`EditTypingPolicy`) says what Clear, Done and back do;
  `EditSurfaceController.endTyping` does it. On iOS the button is Cancel and
  drops what was typed.
- `EditKeyboard` tells a panel of your own whether the keyboard is up;
  `EditSurfaceMetrics.covered` tells a layout how far. A skin of your own in
  `EditSurfaceLayout$Narrow` with a tool that is typed in: show what ends the
  typing over the picture, the tool's bar is under the keyboard.
- `EditorDrawLabels.clearText`, `EditorMotion.drawTop`, and `EditorSwitch.calm`:
  how long what came takes no press.
- The frame around a new text is around its hint. It was as narrow as no
  letters, with the hint hanging out on both sides. A hint wraps, and stands on
  the side its language begins on, as a text that says it.
- **Breaking:** what an empty text shows is `EntitiesController.textHint`, not
  `EntityTextField.hint`; a skin gives it with `EditSkin.textHint`. The default
  `EditorDrawLabels.textHint` is "Add text".
- A tool over the picture plays a video that stands, and it plays on after the
  tool (Android), or plays what is kept from its start without a sound and
  stands after it (iOS). In a window it plays as the editor opens.
- `VideoPlayback`, `VideoEditPolicy.playback` and `avatarPlayback`: what the
  video does at each `VideoPlaybackEvent`, a table per platform to change. Tell
  one of your own tools with `VideoEditController.happened`.
- On phones a video stands after a cut at an end and after the choice of a
  cover. It played on if it did before.
- One row of controls is gone before the next comes. The brushes and the look of
  a text lay over each other half way: in a window they now go down out of the
  bar and come up into it, 100 ms each, on phones one fades out before the other
  fades in. A button's sign shrinks, is swapped and grows.
- `EditorSwitch`, `EditorSwitchMotion` and `EditorSwitchLeg`: that switch, for a
  skin of your own. `EditorMotion.drawRow` and `glyph` are its values.
- **Breaking:** `EditorMotion.videoStage` is an `EditorSwitchMotion`, not a
  `Duration`.
- A chosen quality is seen while the video plays, whatever its player takes to
  start: an uneven or slow one was given up.
- On phones the video plays round the previewed range while the
  quality steps are open, with the preview over it, and goes on past it once
  they close (`VideoEditController.loopInside`). The preview ended with its
  range.
- In a window the play handle of a video stays while an end or what is kept is
  held, whole inside what is kept (`EditorVideoTokens.keepsPlayhead`,
  `VideoEditController.stoodAt`). It went for as long.
- Desktops: a new text is 1/15 of the picture's shorter side high, and may be as
  small as 1/50 of it (`EntitiesPolicy.textSize`, `minTextSize`,
  `textByShorterSide`, `textSizesOn`). It was 1/9 of the width everywhere, which
  is large on a picture that lies. Phones and the web keep that.
- `MediaEditor.open` without a `textLook` starts a text with the policy's size
  and the last colour that was chosen, as an `EditSession` does.
- In a window the button of the host's emoji keeps its sign while they are open:
  no keyboard comes back there.
- The play handle follows the finger on every frame. It moved only when the
  player told something, about ten times a second.
- `VideoEditPolicy.$Android` seeks with every move (`seekInterval` is zero): the
  player takes the next place once a frame shows. The frame that stands is read
  only after a rest while no colours are changed.
- A press no longer has the effect of the app's Material theme, which drew a
  square around the circle. Signs have one ripple in a circle of 20, words one
  on all of the word with corners of 6 (`EditorPressShape.word`), iOS a plate
  (`EditorPressTokens.$IOS`).
- `EditKeys(key, withShift: false)`: a key that means something else with
  Shift, as Enter does in a text.
- **Breaking:** `EditorPress.shape` (`EditorPressShape`: a circle with its
  radius, a row, a word) is in place of `radius` and `fills`.
- `EditorMenuEntry` has a constructor per entry (`EditorMenuEntry.item`,
  `.group`, `.separator`, `.text`, `.custom`), and the signs of a menu are
  `EditorPopoverTokens.checkSign`, `backSign` and `groupSign`.
- `ColorTokens.picker` (`ColorPickerTokens`): the sizes and signs of the colour
  sheet.
- `EditorPressTokens.builder`: a host's own press effect in every button, menu
  and sheet of the editor.
- **Breaking:** `EditorPressTokens.ripple` is never null.
- A video's timeline keeps its frames while a tool hides it, up to 8 MB of them,
  and shows them at once when it is back. They were read again.
- In a window an empty text has its colour and its frame around the hint
  (`EntityTextField.framesHint`), and no dashed frame while it is typed
  (`CanvasMarkTokens.framesTyping`).
- Desktops: the thinnest line is 3.4 wide and the least blur 10.2; a new sticker
  or photo is half of the picture's width, or of its height when it is not wide
  (`EntitiesPolicy.contentByHeight`); the menu of an entity is 156 wide at the
  least (`EditorPopoverTokens.leastEntityWidth`); the colour box has corners
  of 8. In the window the signs of stickers, text and shapes are 28, undo and
  redo stay 24 (`EditorWindowTokens.undoGlyph`), and the play sign is 24.
- A video in the editor's window: a timeline with its times and size, the cover
  chosen with the play handle, the quality steps with their names, and a click
  that plays and pauses. The look is `EditorWindowVideoTokens`, the movement
  `EditorMotion.cover`, the parts the `EditorWindowVideo…` widgets.
- `VideoEditPolicy.$Desktop`, with `leastKept`, `handleInside`, `handleShare`,
  `movesRange`, `coversByHead`, `clickSlop` and `keepsQualityOpen`; and
  `EditPolicy.video` for a behaviour of your own (`copyWith(video: () => ...)`,
  where null is the preset again).
- `VideoEditPolicy.frameRest`: how long a paused video stands before its frame
  is read, 400 ms.
- `VideoEditController.togglePlay`, `stepChoices` and `VideoCoverMotion`.
- `EditorVideoTimeline` and `EditorVideoTrackView` are public.
- **Breaking:** macOS edits videos with `VideoEditPolicy.$Desktop`, and there a
  video rests in the crop.
- **Breaking:** `VideoHandle.range`, and `EditorLabels.play`, `pause` and
  `qualityWhole`.
- `EditSurface.qualityPreview` shows in the crop too.
- A chosen quality is shown when the video turned round its loop meanwhile; it
  was given up.
- `EditorEndSlot`, the second value of `EditorSkin`: a host's own button beside
  the one that finishes the edit, with a place in every form.
- Painting in a window: `EditorWindowDrawSize`, a size line that opens under the
  pointer (`EditorWindowSizeTokens`), and the colours in place of the brushes
  (`EditorWindowColours`, `EditSurfaceController.openColours`).
  `EditorDrawSizeController` is the behaviour of either size control.
- `ColorLine.single`, and Done and Cancel in `ColorPickerSheet`
  (`canCancel`, `accent`). `EditPolicy.cancelsColours`: leaving the box without
  Done gives the colour back. Desktops have ten colours of their own
  (`ColorPalette.desktopPresets`) and keep no last ones.
- With Shift a handle turns by steps: `EntitiesPolicy.handleStep`,
  `PaintPolicy.handleStep`. `PaintPolicy.keepsShape`: a corner keeps the
  proportions of a shape until Ctrl or Cmd is held (`CanvasPointer.isStretching`).
  Both on in `$Desktop`. What is held has a closed hand.
- `CanvasMarkTokens.frameGap`, `frameCap` and `frameRounds`.
- Menus: `EditorMenuPolicy.showsAll`, `EntitiesPolicy.textMenu`,
  `EntitiesController.nextAlign`, and in `EditorPopoverTokens` the look of a line
  under the pointer (`press`), of the marks and the least width.
- `EditorGlyph.filling` and `EditorGlyph.between`: a sign that is filled from its
  middle, and one that goes to another place. `EditorDrawGlyphs.fills`, `edit`,
  `flip`, `bringForward` and `typeface`.
- `EditSlots.paste` and `EditShortcut.paste` (Ctrl+V, Cmd+V on desktops): the
  host gives what is on the clipboard.
- `EditContentRequest.anchor`: the button a panel of the host's opens beside.
- `EditorFocus.letGo` puts the keyboard away and leaves the keys to the editor.
- **Breaking:** `ColorPick` has a `ColorPick$Cancelled`, `EditorGlyph` two new
  kinds and `EditShortcut` a `paste`, for a `switch` over them.
- **Breaking:** `ColorLabels.cancel` is new, for a host that translates.
- **Breaking:** `EntitiesPolicy.$Web` and `$Desktop` are two presets, the
  frame of a desktop lies on the entity.
- The editor's window on macOS, Windows and Linux, at every width: bars that
  float over the page, which is blurred behind; the crop at rest, a second bar
  in a tool. `EditorLook.forEnvironment` picks it, and `MediaEditor.open` does
  without a look. Its values are `EditorWindowTokens` and
  `EditorBackdropTokens`, its parts the `EditorWindow…` widgets.
- `EditSwitchTiming.isInterruptible`: a tool can be left or entered while the
  bars are on their way, which go on from where they are. On in `$Desktop`.
- `EditorGlyph.playing`: a sign that moves once under the pointer.
- `CropPolicy.gridOnPress`, `CropMotion.gridComes` and `copyWith`, and in
  `CropFrameTokens` `dimsAll`, `outlinesShape` and `handleShare`.
- `EditOpening`, `EditSurfaceLayout$Window`, `EditSliding`, `EditorDrawRow`,
  `EditorDrawControls` and `EditorLabels.cornersHint`.
- **Breaking:** desktops rest in the crop (`EditPolicy.$Desktop.restsInCrop`).
- **Breaking:** `EditSurface.padding` and `EditSurfaceMetrics.resting` can be
  null: then the skin's layout says where the picture rests.
- **Breaking:** `EditorDrawOverlay.hasControls` is `hasSize` and `hasTop`.
- Every class of the look has `copyWith`, and `EditorLook.$Desktop` is a preset
  for a window. Take a preset and change one value.
- `EditorLook.form` (`EditorForm`): the parts lie as on a phone, in a column, or
  as in a window. Without one the live width decides, as before.
- New parts of the look: `EditorLook.press` (`EditorPressTokens`: the pointer
  over a button, its ripple, its cursor), `EditorLook.colourTokens`,
  `EditorGlyph.animated`, `EditorSheetForm.box`.
- Menus: `EditorMenuEntry$Separator`, `$Text` and `$Custom`, the keys beside an
  entry, `EditorPopoverSide.aboveEnd`, and in `EditorMenuPolicy` where the mark
  of a choice stands and whether a group opens beside. On desktops a group now
  does.
- `EditPolicy.shortcuts`: a map of keys a host changes. Desktops hear Enter,
  Delete, Ctrl+D and Ctrl+S too.
- `EditPolicy.restsInCrop`, `EditPolicy.colours` and `recentColours`.
- `EditSkin.buildBackdrop`, `isOpaque`, `opening`, `buildOpening`, `press`,
  `noticeMargin`, `noticeFade` and `popupFade`.
- `EditorColourButton`, `EditorAllColoursButton`, `EditorDrawSize`,
  `EditorDrawOverlay` and `EditorEntityMenu` are public.
- **Breaking:** `EditorSkin.isWide(surface)` is gone: ask
  `look.formOf(surface) == EditorForm.column`.
- **Breaking:** `EditSkin.layoutFor(width)` is `layoutOf(surface)`.
- **Breaking:** `EditSwitchTiming` has two movements, `leaving` and `arriving`,
  each an `EditSwitchLeg` with lengths for the bars, the controls and the
  picture, and a curve.
- **Breaking:** `EditorMotion.bars`, `picture`, `curve` and `modeSwitch` are
  gone: `switching` is the way between tools, `opening` the route's, `overlay`,
  `notice` and `popup` those of their names, `choiceCurve` the round choice's.
- **Breaking:** `EditSurfaceController.panel` is the bar and the controls of a
  tool; what lies over the picture follows `picture`.
- **Breaking:** `EditorMenuEntry` has no `label` and `glyph` of its own any
  more, its items and groups have.
- The corners of a sticker are chosen on the desktop: `CropPolicy.cornerRadii`,
  `EditSession.setCornerRadius`, `EditorCropCorners`.
- A video that cannot be encoded here is refused as it opens
  (`VideoNotEncodable`), with a word of its own (`EditorLabels.notEncodable`).
- `SessionQualityPreview`, `EditSurface.qualityPreview` and
  `MediaEditor.open(qualityPreview:)`: the chosen quality is shown in an editor
  of its own too.
- A muted video, which goes as an animation, offers no cover.
- `EditResult.uploadMargin`: what the editor held the estimated size with.
- The colour sheet's tabs and fields and the typeface take a finger 44 high.
- `FakeCutoutPicture` in `testing.dart`.
- Colour and curves on videos are offered: `EditReach` has reached them. The
  enhance slider stays with photos.
- What goes wrong in an edit is a diagnostics event, `EditOp`, also where the
  edit goes on without it. It was a `FlutterError` before, or nothing.
- **Breaking:** `EditReach.movingStickers` is gone: `MotionPolicy.isSupported`
  says whether content moves in a result.
- A stroke, a brush, a colour or a size chosen while an arrow's head still grows
  counts: the arrow is there at once. A colour tried on a shape stays when the
  eyedropper is put away without one.
- Done, taken back and tapped again at once: the first attempt no longer deletes
  the user's own pictures in the second one's result.
- **Breaking:** `EntityPicture` answers with a `HostPicture`: wrap an image in
  `HostPicture.still`. `HostPicture.animated` (a duration, a frame rate and a
  picture at a time) plays in the editor.
- What plays also moves in what is sent. `EditResult.motion` holds a loop of
  frames for each content, for `PreparationEdits.motion`; its files are in
  `EditResult.files`. A photo with such content goes as a short video without
  sound (`EditResult.becomesVideo`); `EditLimits.photoMoves` keeps it a still.
  `EditResult.motionLoss` and `EditNotice$MotionLost` say what was not kept: on
  the web and on desktops other than a Mac nothing moves. `MotionPolicy` has
  the sizes, lengths and the limit of bytes.
- A sticker with something that moves is an animation: WebM with transparency,
  0.8 to 3 seconds, within 255 KB (`EditScenario.sticker`,
  `EditLimits.photoAnimates`). Give the session or `MediaEditor.open` an
  `animationEncoder`; without one it is a still of the first frame, and
  `EditResult.motionLoss` says so. `EditResult.kind` says what a result is.
- The host's emoji in a text: `EntitiesController.insert` takes a picture, one
  character of the text for the caret, a selection, copying and undo. They move
  in the field, in the preview and in what is sent. `EditSlots.textPanel` takes
  the host's emoji panel, which has the keyboard's place and gives it back.
- **Breaking:** `EntityTextField` takes `EditPreview.pictures` in place of a
  `RenderContent`.
- Over a video, what moves follows the video's time and stands when it does.
- Scenarios (`EditScenario`), the tool table and its limits per platform
  (`EditToolTable`, `EditReach`), behaviour presets (`EditPolicy`,
  `EditPolicyScope`), and the look's `EditorTokens`, `EditorLabels` and
  `EditorMotion`.
- `EditRender.still` makes a file from a source and an `EditRecipe` without a
  widget; `EditPreview` draws the same picture while the recipe changes. An
  edit that cannot be drawn fails the still.
- The crop: `CropController` with its `CropPolicy` and `CropMotion` presets,
  and `CropView`, which shows it and takes the gestures.
- `EditCanvas` shows the result, zooms it, and gives the gestures to the active
  tool, which meets `CanvasTool`.
- `EditPreview.video` shows a recipe over a `VideoSurface`, and `EditCanvas` puts
  the moving picture under it. Paused, the frame is drawn like a photo, so the
  colour tools answer at once; `EditSession` opens a video with it.
- A video's controls: timeline, sound, quality steps and cover
  (`EditorVideoControls`), in the editor and on a host's own page. The tools of
  a video are offered now; colours follow.
- `VideoQualityPreview` shows a range of the video in the quality the user
  chose, over the video itself, before it is sent. How much of it is
  `VideoEditPolicy.previewLength`: 5 seconds on Android, 15 on iOS and macOS.
- `EditSession.save` makes the files of what is finished while the user goes
  on. The result of an edited video has a picture that stands for it: its cover
  or first frame, with the edit.
- An example app with the crop on its own.
- The video tools without their view: `VideoEditController` trims, mutes,
  picks a quality step, a cover and the still of an avatar on a
  `VideoSurface`, with the frames of its timeline (`VideoStrip`) and
  `VideoCoverPicker`. It tells the size of the result before sending and why
  finishing is refused. `VideoEditPolicy` has presets for Android and iOS;
  `VideoLadder` holds the quality steps.
- `EditorMemory` is where a host keeps the choices the editor opens with
  again, first the last video quality. `testing.dart` has a fake and a
  contract suite.
- The colour tools without their view: `AdjustController` and its
  `AdjustPolicy` presets, and `AdjustCanvas`, which moves the regional blur and
  the tone curves under fingers on the picture. `EditPreview` and
  `EditRender.still` draw every tool of a photo. Skin is offered only for a
  picture with a face: a host with a detector sets `AdjustController.hasFace`.
- Painting without its toolbar: `PaintController` with strokes, an eraser and
  shapes, its `PaintPolicy` presets, and the paint in the render. The blur brush
  is there for photos only. Resting, Shift, snapping, copies and shapes drawn
  by hand are fields of the policy. Colours and sizes come back from the
  `EditorMemory`.
- Choosing a colour, for every tool: `ColorPalette`, `ColorLine`,
  `ColorPickerSheet`, `Eyedropper` and `ColorMemory`, on the editor's own
  `EditorSheet`.
- Texts, host content and photos over the picture: `EntitiesController`, its
  `EntitiesPolicy` presets, and the `EntitiesScene` a canvas draws. The render
  draws them; host content comes through `RenderContent.entityPicture`.
- Texts in four styles, with typefaces by key (`EntityTypefaces`) and the
  host's pictures among the letters, and `EntityTextField` to edit one on the
  canvas. A large paste gets smaller letters (`EntityPasteFit`).
- `EditSession` joins the tools without a widget: saved edits open again, one
  undo over all tools, cancel per tool, and Done to an `EditResult` with its
  files. `EditFiles` is where they go, with a fake and a contract suite in
  `testing.dart`.
- `EditRender.overlay` makes the image that is laid over a video.
- Needs Flutter 3.41 or later.
- The cutout: `CutoutController` with its `CutoutPolicy` presets picks an object
  that a `SubjectSegmenter` found (`EditSlots.segmenter`), erases, restores and
  draws an outline. The render draws it, and the sticker editor has its panel.
- `EditRender.still` takes `maxBytes`, and `EditBrief.maxBytes` holds a photo to
  its scenario's limit. Past it the still fails with
  `EditRenderFailed.tooLarge`.
- The editor's screen for photos: `MediaEditor.open` shows it in a route,
  `EditSurface` with its `EditSurfaceController` is the same as a widget.
  `EditSlots` holds the host's bars, content picker and face detector;
  `EditSkin` and `EditModePanel` are what a look fills in, and `EditorSkin` is
  the shipped one.
- `EditEntryRow`, drawn by `EditSkin.buildEntryRow`: the tools on a host's page
  before an edit is open. `EditSurface` takes the page's `background`, its own
  `toolRow`, and a `coverDelay` for a finish too short to be told of.
- Drawing, texts and stickers in the shipped look: the brushes, their size,
  colours and shapes, a text's letters and style, undo, and the frame and
  handles on the picture (`EntityMarks`, `PaintMarksPainter`). `EditorLook.draw`
  holds their words, signs and tokens.
- `EditorMenu` is the editor's one menu, a row or a column by the platform's
  `EditorMenuPolicy`; `EditPopups.show(keepsKeyboard: true)` leaves an open
  keyboard as it is.
- The example opens the whole editor and shows a host's own screen over the
  session.
- The look of the tools' row, the crop and the colour tools: signs instead of
  words (`EditorGlyphs`, replaceable one by one), the wheel, sliders whose
  number takes the place of their name, tints, and the blur's region and the
  tone curves drawn on the picture (`AdjustScenePainter`). `EditorLabels` has
  every word, `EditorTokens` every size and colour. An app needs
  `uses-material-design: true` for the signs. `EditorSlider`, `EditorOption`,
  `EditorGlyphButton` and `EditorPill` are there for panels of your own.
- The layout of a wide window (`EditSurfaceLayout$Wide`): the picture beside a
  column with the tools, their controls, undo, Cancel and Done. A panel of your
  own fills the column with `EditPanelLayout.fillsColumn`; `EditSkin.buildEnds`
  draws what closes the edit there.
- Keys for undo and redo beside Escape (`EditShortcut`). They leave a text that
  is being typed alone.
- The brush shows under a mouse as large as it draws
  (`PaintController.brushMark`, `CutoutController.brushMark`), and a trackpad's
  pinch in a browser zooms.
- A stroke, a slider or a crop under way is kept when the window is resized.
- `EditSlots.confirmDiscard` is given a `BuildContext` inside the editor, so a
  host shows its own dialog over it.
- Fixed: in a browser the picture went away after its first frame.
