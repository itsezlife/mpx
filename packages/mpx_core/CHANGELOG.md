# Changelog

## Unreleased

- **Breaking**: `SpeechModel.id` and `SpeechModelLanguage.modelId` are a
  `SpeechModelId`. Write `SpeechModelId('id')` where one is made.
- **Breaking**: `RecordRecogniser.recognise` is `listen`, which gives a
  `RecordListening`: push each block with `hear`, and put what was given to the
  stream of texts into its `speech`, a `LiveSpeech` with the stage, the language
  and the words that are still provisional. Recognise and download nothing before
  `begin`; finish the text at `pause`; end with the stage done or failed in place
  of closing the stream or an error. While a model waits for a person to ask for
  it, the stage is `LiveSpeechStage.needsModel`.
- **Breaking**: `LiveRecording` and `LiveDictation` take `speech`, a `LiveSpeech`,
  in place of `transcript` and `text`, which are still there to read. Write
  `LiveRecording(speech: LiveSpeech(text: text))`.
- **Breaking**: `RecordSpeechPolicy.lastWordsWithin` is gone: last words are
  waited for, however late a model loads. `RecordPhase.finishing` has a `speech`
  while they are; offer `RecordSession.skipLastWords` and `cancel` there.
  `stalledAfter` bounds a recogniser that says nothing while it should write.
- **Breaking**: `RecordSpeechPolicy` has presets for iOS, the desktop and the web,
  which were off, and the slide into a dictation is off on Android too. A host
  without a `RecordSpeech` sees no change; `off` and `copyWith(slides: true)` give
  back what was.
- **Breaking** for an exhaustive switch: `RecordRefusal.speech`, with the
  recogniser's reason, and `RecordIntent.skipLastWords`. A recogniser that broke
  down was `RecordRefusal.failed`.
- **Breaking** for other implementers of `RecordSession`: `skipLastWords`,
  `pickLanguage` and `dictationChanges`, and `keepText` in a preview.
- **Breaking** for tests: `RecordDictationContract.run` takes `holdWords` and
  `endWords`, `RecordRecogniserHarness` has `hears` for `afterSpeech`, and
  `FakeRecordListening.isSoundDone` is `isSoundOver`. The fake hears a recording
  from its start; `hasBegun` says whether its text was asked for.
- `KeyboardLanguages`: the languages of the user's keyboards, that of the one in
  use first, and when they change. `PlatformKeyboardLanguages` reads them on
  Android, iOS, macOS and Windows; a browser tells its own languages, and Linux
  nothing. The package has an Apple privacy manifest for it.
- `ClipRecogniser`: writes down a finished recording, on the device or by a
  service; `SpokenClip`, `ClipHearing`, `HeardClip`, `SpeechFailure`.
- `SpeechModels`: the models on the device and the languages a person chose,
  without a widget.
- `ClipSounds`: the sound of a clip as samples, in pieces.
- `RecordSpeech.languagesFor` and `changes`; `RecordPhase.starting`'s `isLocked`;
  `RecordPhase.preview`'s `speech` and `awaitsWords`.
- `SpokenWord.isProvisional`; `SpokenText.untimed`, `committed` and `ranges`.
  `SpokenText.toString` no longer has the text in it.
- **Breaking** for other implementers: `RecordSession.zoom` and `endZoom`, and
  `RecordCamera.canZoom`: a pinch on the camera of a round video.
- `RecordedTake.cover`: the first picture of a round video.
- **Breaking** for other implementers: `SoundDeviceLayer.outputDelay`, how long a
  sound handed to the output is on its way. The output closes only after that.
- `BindingOp.attemptFailed`: an attempt that failed is told to the diagnostics,
  a failed download as a warning. It was told to nobody.
- A sound and a file (`MediaKind.hasPicture` is false) are downloaded by a
  surface as any other content: `AssetBinding.download` brings the bytes, and the
  transfer ends once they are here. It failed for want of a decoder.
- `RaiseDetector`: the phone at the ear. `PlatformEarSensors.detector()` given to
  `PolicySoundArbiter(ear:)` moves a voice to the earpiece, darkens the screen
  there and tells the surface in front (`RaiseSurface`) of a raise with nothing
  playing. When that is, is a `RaisePolicy`. An Android app declares `WAKE_LOCK`
  for the dark screen. Tried on a phone lying still, not yet at an ear.
- `SoundRoutePolicy.earGain`: how much louder a sound is at the earpiece.
- `FakeEarSensors`, `FakeRaiseDetector` and their contracts in `testing.dart`.
- `AndroidSoundHands` tells of a phone call, ringing or answered, as an
  interruption: playback pauses and stays paused, a recording ends in its
  preview. No permission is asked.
- **Breaking**: `SoundClaim` and `SoundDecision.hold` lose `outlivesScreen` and
  `outlivesForeground`, which nothing read. Leave them out.
- **Breaking**: `RecordGesturePolicy.copyWith` takes `narrowTouch` and
  `narrowMouse` as functions, so that null can be set.
- `SoundRoutePolicy.playsAtEar`: a paused voice raised to the ear plays. On for
  iOS.
- A platform call of the sound hands that throws, or that does not answer in ten
  seconds, is a failed answer and a `SoundOp` event; the next decision goes on.
- A listener of the arbiter that throws no longer keeps the others from hearing.
- `SampleTime`: samples to time and back, always to the nearest sample.
- `NativeSoundFilesContract`, `ArrivingSoundBytes` and `CalledSoundFile` in
  `testing.dart`; `FakeTrackedTransfers.hold`, `letGo` and `leaseError`;
  `FakeRecordTextSink.sendError`.
- `TrackedTransfers.download` says how a caller knows that nothing was started;
  `FakeTrackedTransfers.canDownload` stands in for transfers that only upload.
- `MediaKind.audio`: sound without a picture. No decoder can be registered for it.
- `SoundAnswer.refused`: a holder whose player the platform does not let sound. Its
  claim ends as `SoundRefusal.activationFailed`.
- `NativeSoundFiles`: a codec opens a sound file for native code to read, without
  Dart in between. `NativeSoundStreams` also opens one whose bytes are still on
  their way (`NativeSoundBytes`): where some are missing it says so instead of
  waiting.
- `PlainSoundFiles`: WAV, MP3 and FLAC files for native code to read, where the
  sound device layer is.
- `SoundArbiter`: the one owner of an app's sound. Whatever sounds or records
  files a `SoundClaim`, does what the `SoundVerdict` says and disposes its
  handle. `PolicySoundArbiter` follows a replaceable `SoundPolicy` and works
  through `SoundHands`, the platform side. A refusal is a typed
  `SoundRefusal`; `holders` says who sounds now (`SoundHoldersListenable` for
  widgets). `FakeSoundArbiter`, `FakeSoundHands`, `SoundArbiterContract` and
  `SoundHandsContract` in `testing.dart`.
- `SoundMeasurement` and `SoundProbe` in `testing.dart` measure the arbiter on a
  device: from a system event to a silent player, and the latency of a sample.
  The probe's native side is in `mpx_player`'s example.
- `WebSoundHands`: the platform side of the web. A start in one tab of the app
  pauses its other tabs, whoever is signed in to them, and a start the browser
  would refuse because the page was not touched yet is a refused claim.
  `PlatformSoundHands.forPlatform` gives the platform's side.
- `DesktopSoundHands` and `SoundDeviceLayer`: Windows and Linux have one output
  that mixes everything the app plays, a choice of output and input device, and
  go on in the default device when theirs is unplugged. Run on silent devices
  only so far. macOS
  gets the layer with the user define `sound_device_layer: true`.
  A device that hangs while it opens counts as none after three seconds
  (`SoundDeviceLayer.open(limit:)`).
  `SoundDeviceLayer.decode` reads a whole WAV, MP3 or FLAC file into samples.
  `FakeSoundDeviceLayer` and `SoundDeviceLayerContract` in `testing.dart`.
- `AppleSoundHands`: iOS and macOS. On iOS they own the app's audio session
  and set it as `AppleSoundSetup` says for each decision, replaceable with
  `setupOf`; no call of it is made on the main thread. Once nothing holds the
  sound the session rests in the state the policy names, and after a lost sound
  service everything is set again. macOS has no session: they report an output
  that goes away.
- `AndroidSoundHands`: Android. One audio focus request serves whatever sounds,
  set as `AndroidSoundSetup` says for each decision, replaceable with `setupOf`.
  They report a loss of the focus, a pulled headset and the phone at the ear,
  and make no call on the main thread. No permission is asked.
- `SoundReflexHands`: hands that can be told ahead which outputs to pause as an
  event begins, before Dart hears of it. The arbiter arms them from its table,
  for each handle that names its output (`SoundHandle.outputId`).
- `SoundPolicies`: a preset for Android, iOS, the desktop and the web, and
  `videoOnly` for an app that plays only video. Change one cell with
  `SoundArbitrationPolicy.withCell`, or write your own policy.
- `RecordSession`: what a record control draws and calls, for voice and round
  video, with no recorder behind it yet. A sealed `RecordPhase`, cue events,
  the `RecordedTake`, and the host's `RecordTakeStore`, `RecordSender` and
  `RecordRules`. A fake and a contract suite for each seam in
  `testing.dart`.
- `RecordSession.leave` takes `mayAsk`, and may answer `asksToPause`. A resume
  that is refused goes back to what was there; a recording sent or stopped while
  it starts is too short. `RecordSkinPolicies` has the hints of each platform.
- `RecordPhase.preview` has `canRecordOn`: false where the recorder cannot go on
  after a finished take, as for a round video. A resume is ignored there.
- `RecordSession.switchCamera` and `setFlash` for a round video that records;
  `LiveRecording.camera` (`RecordCamera`) says what the camera can do and does.
  `RecordSession.longestOf` says how long a kind may be.
- `RecordPhase.starting` has a `step` (`RecordStartStep`: checking, asking the
  person, opening the device) and, where it is known before it opens, the
  `camera` of a round. A session tells of the phase more than once while it
  starts. `RecordSessionHarness` has `askNext`, `answer` and `knowsCamera`.
- A preview is played, paused and sought through `RecordSession`
  (`playPreview`, `pausePreview`, `seekPreview`); `RecordPhase$Preview.playback`
  says how, with the reason of a refused play. `trimRules` says whether and how
  a take may be cut, and `trim` holds a range to it. The player is behind the
  `RecordPreviewEngine` seam, with a fake and a contract suite.
- Dictation and the live transcript of a voice, behind the host's recogniser:
  `RecordSpeech` with `RecordRecogniser` and `RecordTextSink`, `SpokenText`,
  three phases (`dictatingHeld`, `dictatingLocked`, `dictationPaused`) and the
  intents `dictate`, `keepText` and `sendText`. `RecordSpeechPolicy` has them on
  for Android and off elsewhere. Without a `RecordSpeech` none is reachable.
- `RecordGesturePolicy`: how pointers and keys become the intents of a
  recording, as a pure function a control steps with raw events. It also gives
  the progress toward cancel and toward the lock. `RecordGesturePolicies` has a
  preset for Android, iOS, the desktop and the web; every threshold is a value.
- `OggOpusCodec`: the seam through which Ogg/Opus files are written, read with
  seek, cropped and joined. `FakeOggOpusCodec` and `OggOpusCodecContract` in
  `testing.dart`.
- `AudioWaveform` with its packed form (`AudioWaveformCodec`, 5 bits a peak) and
  `AudioWaveformBuilder`, which makes one from samples while they come.
- A surface that does not loop (`AssetProfile.loop` false) and takes over an
  entry another surface looped goes on from the frame on show, plays that pass
  to its end and holds its rest frame. `AssetPlaybackContract` checks it.
- `VideoSurface.seekTo` says what quick seeks do, and the contract holds it: the
  last place counts, and none comes after it.
- `ExportSettings.cornerRadius` and `ExportSettings.outputOf`: the corners the
  user chose for a picture that is cut to a rounded rectangle.
- `PixelImage.straight`: its colours without the alpha multiplied in.
- iOS and macOS: `MpxVideoCompositor.frameTime`: when the frame that shows at a
  time begins.
- iOS and macOS: `MpxVideoCompositor` draws black until a video has its first
  picture. An export or a player with effects used to fail on a video whose
  picture begins later than its sound.
- `SourceVideo.isEncodable` is false for a video this device can play and not
  encode; `PreparationFailed.unsupported` is the code for it.
- `EditRecipe` describes every edit of a picture or a video as one immutable
  value over the untouched original. It has six parts, each usable alone:
  `GeometryPart`, `AdjustPart`, `PaintPart`, `EntitiesPart`, `CutoutPart` and
  `VideoPart`. A part that changes nothing is absent and values are rounded
  where they are made, so "has changes" is plain inequality.
  `EditRecipeCodec` (a JSON-safe map) and `EditRecipeBytesCodec` store it;
  `RestoredRecipe.read` gives back the whole recipe or says why not (corrupt,
  newer, a file missing). `ExportSettings` (with `ExportSettingsCodec`) holds
  what the user chose about the file, `OutputSpec` what the host wants of an
  exported still.
- `CancellationToken.onCancel` returns a function that takes the callback back.
  Call it when the work has ended: a token that serves many pieces of work held
  each one's data for its whole life.
- `AnimationEncoder.encodeAnimation`: the seam through which rendered frames
  become an animated file with transparency (WebM), held to a limit of bytes.
  Optional: `isAvailable` says whether there is an encoder.
  `FakeAnimationEncoder` and `AnimationEncoderContract` in `testing.dart`.
  `FrameLoopIndex` reads a frame loop one frame at a time.
- `VideoExcerpts`: the seam through which an editor sees a range of a video as
  its export would look. `FakeVideoExcerpts` and `VideoExcerptsContract` in
  `testing.dart`.
- `PreparationEdits.still`: the picture that stands for an edited video, which
  its prepared thumbnail is made from.
- An editor's seams to the platform, each with a fake and a contract suite in
  `testing.dart`. `PixelEncoder` writes rendered pixels (`PixelImage`) as
  JPEG, PNG or, where there is an encoder, WebP. `VideoSurface` is a video as
  an editor sees it: play, pause, seek, a loop range and its picture;
  `VideoFrameReader` reads one frame at a time and `VideoEffectChain` takes
  live colour changes, with `AdjustSupport` saying which it can draw.
  `SubjectSegmenter` finds the subjects of a still.
- `VideoSurface.standingAt` tells the frame the picture stands still on, until
  it has another. A surface of a host's own gains it.
- `VideoTone` holds the colour changes of a video as the platform sides read
  them, and `VideoTone.support` the tools a video can have. On Android the
  package brings `VideoTone` and `ToneProgram` (Kotlin), the OpenGL ES program
  the export and the player draw with; on iOS and macOS `MpxVideoCompositor`
  (Swift), a video compositor with a Metal pass. `VideoToneParity` in `testing.dart`
  holds a renderer to the formulas.
- `VideoOutput` works out what sending a video makes of it before anything
  runs: the frame, the length, whether samples are copied, and about how many
  bytes. `SourceVideo`, `SourceCodec` and `CompressionPlan` moved here from
  `mpx_capture`, whose transcode plan is built from it.
- Four more steps in `CompressionPreset` (`bySide`: `side480`, `side854`,
  `side1280`, `side1920`), whose bitrate follows the short side of the frame.
  The steps before them and what is offered by default are unchanged.
- `ToneValues` turns an `AdjustPart` into the numbers a colour shader takes,
  the same for pictures and videos; `ToneReference` in `testing.dart` is every
  formula in Dart, to test a shader against. `ToneCurveTable` is the tone
  curves as the small picture a shader looks them up in, `EnhanceTable` what
  the local contrast tool learns from a picture; `EnhanceReference` is that
  tool's formula.
- `PreparationInput.edits` carries the edits of an item to its preparation:
  the recipe, the overlay image, the export settings and the directory of
  their files. An implementation that cannot apply them fails with
  `PreparationFailed.unsupportedEdits` instead of sending the original. An
  edited input is stored as version 2; an input without edits is stored as
  before.
- `PreparationEdits.motion` carries what moves over an edited item
  (`EditMotion`): the loops with their places, the image drawn above them,
  and for a photo the picture that becomes a short video. A `FrameLoop` is
  such a loop, `FrameLoopPacker` writes its file and `FrameLoopFile` reads
  it; `FrameLoopSample` in `testing.dart` has small ones to test a reader
  with. An input with motion is stored as version 3.
- `PreparationFailed.damagedFile`: a file the edits name is not what it should
  be.
- For the native sides: readers of a loop's file and a pass that blends
  pictures over a frame, `FrameLoopFile`, `FrameLoopTexture` and `LayerProgram`
  in Kotlin, `MpxVideoMovingOverlay` and `MpxVideoStill` in Swift.
- **Breaking:** change signals are Flutter foundation's; `listen` is no
  longer a dependency. `AssetBinding` is a foundation `Listenable` (its base
  mixes in foundation's `ChangeNotifier`), so it goes straight into
  `ListenableBuilder` and `Listenable.merge`, and a binding written outside
  the package implements foundation's type. A `CancellationToken` callback
  that throws is reported to `FlutterError.reportError` and the others still
  run; before, it went to `package:listen`'s `Listenable.onError`, which a
  host had to set to keep the other callbacks running.

- `AssetProfile.rasterPreview` (true by default) says whether a surface
  shows the content's raster preview, the blurred picture of a few dozen
  pixels that a descriptor carries or the pipeline derived. A surface that
  sets it false sees `AssetStage.none` at that stage and paints its
  placeholder, and the binding keeps no such preview as its stand-in, so
  the thumbnail or the content rises over the placeholder. An outline
  preview shows either way. Before, every surface showed it: content drawn
  over a transparent ground (a sticker) faded in over a blurred square that
  showed through its transparent parts until the fade ended. Surfaces that
  leave the profile as it was see no change.
- `AssetPipeline.warmPreviews(keys)` decodes, ahead of any surface, the
  preview each key's first attach would draw: the raster preview its known
  descriptor carries, else the one the pipeline derived and stored. It
  answers how many are decoded. A host about to show a window of content
  after a cold start (the messages a chat opens at) calls it, under its own
  deadline, so those surfaces draw their preview in the frame they first
  paint. Before, only `warmPreview(descriptor)` warmed, and only a
  descriptor's own preview: content whose preview lived in the store
  painted nothing for its first frames while the store was read on its
  worker and the preview decoded.
- `MiniThumbnail.encode(bytes)` makes the small preview a descriptor
  carries from an encoded still: at most 40 px on its longer side,
  unblurred, PNG, the form the pipeline stores the previews it derives in.
  A host keeps it with its own record of the content (a sent item), so the
  content has its preview again after a restart without reading anything.
- A sent upload (`AssetTransfer.sent`: its upload finished or was reused,
  its content not yet published) keeps the upload's cancel over a full
  ring (`MediaStatus.progress(1, upload: true)`) until it reads `none`,
  and its cancel still goes to the seam's `cancel(key)`; `sent.isSending`
  is true. Before, it showed no control the moment its bytes were out, so
  a single item looked sent while its message waited for the server. A
  host that marks a finished item another way (an album item's check)
  still shows that in its place; code that read `sent` as no control sees
  the cancel.
- A clip the kind's decoder cannot read reaches its fallback on every
  attempt, also when its derived preview is stored. Before, a stored
  preview stood for the still: once the budget evicted a clip's platform
  still, or after a restart, its cell showed the blurred preview for good.
  `FakeDecoder(firstFrameOnly: true)` now draws stills (not animated, still
  tier), as a still-only fallback does.
- `MediaStatusStyle.checkArcFade`: an upload's arc fades out as its cross
  turns into the check, instead of dropping as the change starts. Android
  holds it to a quarter of the 360 ms change and fades it out by the half;
  desktop fades it linearly over the change, now 350 ms
  (`checkDuration`); iOS keeps dropping it. `MediaStatusPainting.paint`
  takes the arc's own `arcOpacity`.
- A status control that comes with a progress shows that arc from its
  first frame; before, it eased down to nothing on its first tick.
- `AssetPipeline.warmPreview` knows a descriptor and decodes its raster
  preview ahead of any surface, so the first attach of its content draws
  the preview in the frame it first paints. A host with its own picture of
  content it is about to show (an outgoing item's thumbnail) calls it
  before the surface goes in; without it the first frames drew nothing.
- `MediaStatusIcon.check`: a check with no action and no label, for an
  item whose upload finished while the rest of its message sends. An
  upload's cross turns into it over `MediaStatusStyle.checkDuration`
  (Android 360 ms; null takes `morphDuration`), its ring gone; a switch
  over `MediaStatusIcon` gains a case.
- `AssetTransfer.waitingToSend`: an upload accepted and not started (queued
  behind others, or its file still being made), an `AssetTransfer$Waiting`
  whose `upload` is set. Its surfaces show it over the content's local
  picture as the ring at its least sweep with an upload's cancel ("Cancel
  upload"), and a burst of cancels forwards one, as for `sending`. Before,
  a queued upload read `waiting`, a download's wait, which a surface hides
  once its picture is final: every queued item of a sending message lost
  its cross as soon as its local picture landed. `AssetTransfer.isSending`
  is true for both upload states; `waitingToSend.isActive` is false, as
  for `sending`. A tracked implementation that read `waiting` for a queued
  upload reads `waitingToSend` now.
- The asset cache reports its memory: `AssetCacheOp` events of category
  `assets` (`budgets` when made and set, `evicted` with the tier, bytes,
  reason and the tier after it, `redecoded` for content made again after
  an eviction) and `AssetCacheScope.usage`, a snapshot per tier of the
  budget, bytes, pinned and unpinned bytes, entries, evictions and
  re-decodes.
- `AssetPresets.picture` decodes a picture only as large as its box draws
  it: covering a cover box, fitted in a contain box, each side on its rung
  and never above the picture's own size. A list cell of a 1280 px photo
  decodes its own few hundred pixels, not the photo.
- `AssetCacheBudgets.scaled` scales each tier's budget to the memory the
  device grants the app, by an `AssetBudgetScale` (a fraction between a
  floor and a ceiling); an unread device gets a fallback, a low-memory one
  the floors.
- A media cell's status control no longer spins while its transfer is not
  measured yet: `MediaProgressLook.stockFor` is the measured arc for every
  kind, and `AssetLoadState.status` and `MediaStatusControl.binding`
  default to it, so a waiting download or upload is the arc at its least
  sweep turning at its own pace, and the first bytes grow it with no jump.
  A host that wants the spinner asks for it through
  `AssetViewSkin.progress`. Existing code that expected a video's waiting
  status to have no progress now sees 0.
- The desktop arc's asymptotic ease runs from the value at the change by
  the time since it (half the step after 350 ms at any frame rate); it
  used to close a share of the gap per frame. The iOS arc's centreline
  sits half its line further in (`arcInset` 3.625).
- The media badge follows each platform's rules (`MediaSizeFormat`):
  moving bytes replace the time (an iOS download goes under it); Android
  shows no size before the first byte and pads a narrow percent to two
  digits (" 0%"); iOS writes each unit with its tenths cut down
  ("1.2 MB / 4.5 MB") and keeps the time of a narrow cell that uploads;
  desktop writes one unit up to megabytes ("100 / 300 KB",
  "1.2 / 4.5 MB") and shows no badge on a narrow cell. New fields:
  `truncates`, `pairUpToMegabytes`, `percentDigits`, `sizeAfterFirstByte`,
  `timeWhileDownloading`, and `narrowIdle` / `narrowUpload` /
  `narrowDownload` (`MediaNarrowBadge`). `MediaSizePairForm
  .tenthsOfMegabyte` is gone (desktop is `sharedUnit` with
  `pairUpToMegabytes`). A badge used to stack the time over the bytes.
- Badge boxes: Android 6 aside and 0.75 above and below (16.5 high),
  fading over 160 ms; iOS 7 aside; desktop a pill.

- A surface mounting in a build (a second view of a content, a cell sized
  by its layout) no longer fails that build: the attach that starts the
  content's attempt may learn its descriptor at once, and the other
  surfaces of the content now hear it after the frame instead of being
  marked dirty while the subtree builds.
- `TrackedTransfers.readBytes(key)`: the whole content's bytes, for a
  keeper that lends no file (the web).
- An animation that arrives over a first frame the view already shows (its
  own still, or a sibling's it borrowed at the attach) swaps in at once
  instead of fading in from nothing: a sticker or custom emoji opened at a
  new size (a preview, an embed in text) no longer blinks out and fades
  back.
- Tracked transfers: the `TrackedTransfers` seam (`download(key, origin:)`
  with `TransferOrigin.user` / `auto`, `watch(key)`, `cancel(key)`,
  `leaseFile(key)` lending a `ContentFileLease`). `AssetCacheScope(tracked:)`
  takes one: the download of a surface attached with `tracksTransfer: true`
  (an `AssetView` whose status is the full or the compact control) goes
  through it, once per content, and every surface of the content reads its
  transfer from `watch`; cancel goes to `cancel(key)`. Thumbnails, previews,
  glyphs and surfaces without such a control stay the scope's own fetches,
  and a scope without the seam downloads as before. The bindings report
  `binding.trackedDownload`, `cancelForwarded` and `untracked`;
  `binding.mapped` is the seam implementation's to report, with the job.
- `AssetTransfer.sending(sent, total)` and `AssetTransfer.sent`: an upload
  whose source is the content, and its end before the content is
  published. Only a tracked transfer reports them. Code that switches
  exhaustively over `AssetTransfer` needs the two cases.
- The status control shows an upload: `sending` is a ring of the bytes sent
  with a cancel (`MediaStatus.upload`, read as "Cancel upload",
  `MediaStatusStrings.cancelUpload`) that goes to the seam's `cancel(key)`,
  and the badge reads "sent / total"; `sent` shows no ring and keeps the
  picture. Code that compares `MediaStatus` values sees the new field.
- Media preparation: the `MediaPreparation` seam (`prepare(input, intent)`
  returning a `PreparationHandle` with progress, the `PreparedMedia` and
  cancel; failures `PreparationCancelled` and `PreparationFailed(code)`).
  `PreparationInput`, `PreparationIntent`, `CompressionPreset`,
  `PreparedKind` and `PreparedMedia` moved here from `mpx_capture`, compare
  by value, and `PreparedMedia` gained `thumbnailPath`.
  `PreparationInputCodec`, `PreparationIntentCodec` and
  `PreparedMediaCodec` are their stored form, version 1, for journals and
  reuse tables.
- `testing.dart`: `FakeTrackedTransfers`, `FakeMediaPreparation`, and the
  `TrackedTransfersContract` and `MediaPreparationContract` suites.
- Diagnostics events: `MpxDiagnostics.current`, one process-wide policy the
  host sets at start (`silent` by default, `developer` logging under `mpx`,
  or `onEvent` with a `minLevel`), and `MpxEvent` (level, an operation from
  the reporting package's own `DiagnosticOp` enum and its category, the
  `jobId` / `itemId` / `mediaKey` / `tag` ids, a few numeric, boolean or
  short string fields, error and stack trace). `emit` builds its fields
  only when the level is enabled; a sink that throws is ignored. The core's
  own operations are `BindingOp`. `MpxTrace` adds `Timeline` sections named
  `mpx.<category>.<op>` behind the `mpx.trace` define, compiled out by
  default. `testing.dart` has `RecordingDiagnostics` (`install` restores
  the previous policy after the test), `isMpxEvent` and the
  `MpxDiagnosticsContract` suite.
- `AssetLoadState.standsStill`: a binding that asked for motion and settled on
  a picture that does not move (a video its decoder could not play, shown by
  its first frame).
- A streamable video that is not local shows play in the centre only where
  the host gives an `onPlay` to stream it and the content waits for the
  reader; a download that runs, or a surface with no `onPlay` (a feed tile),
  shows its arc and cancel, as any other content.
- `MediaSpinnerStyle.motion`: `MediaSpinnerMotion.chase` is the platform's
  spinner (the head grows accelerating, the start jumps by the longest sweep
  and the tail decelerates onto the head), `swing` the sine it was. The
  Android styles chase.
- A still's decode no longer follows its box pixel by pixel. `AssetPresets`
  rounds each side up to a ladder of sizes, three to an octave (... 320,
  410, 512, 640 ...), and `AssetCacheScope.attach` draws a finished still up
  to twice as large instead of decoding a smaller spec. Dragging a desktop
  window decodes once per rung the box grows across, and nothing as it
  shrinks. Presets now decode slightly larger than their box (a 200 px
  circle is decoded at 205 px), and `isAttached` / `contains` answer for the
  covering still's spec.
- `AssetViewSkin.failure`: what a view shows over its picture while its
  media failed, given the state and the stock part, which is nothing (the
  picture stays; the status control's download is the
  retry).
- A GIF's download arc is its measured arc again: before its bytes are
  measured it stands at nothing and turns, as a GIF cell does, and
  never swings as the video loading's spinner, which the shared status
  control had given it. The choice is per kind of media in the skin
  (`MediaProgressLook`, `AssetViewSkin.progress`; stock: a GIF, an animated
  image or a GIF sent as a silent video loop, keeps the measured arc, a
  video spins).
- **Breaking:** the loading state is headless and the look a skin.
  `AssetLoadState` (the stage and the download, with `loading`, `fraction`,
  `failed`, `shown`, `status()`) is what the stock chrome reads;
  `AssetViewSkin` replaces the status control, the badge or the picture's
  entrance, each builder given the state and the stock part
  (`AssetView.skin`, `AssetStatusOverlay.skin`,
  `MediaLoadingStyleScope.skin`, the view's parts over the scope's);
  `AssetLoadStateBuilder` hands the state of any media (or of a binding a
  caller holds) to a host's own widget. `statusBuilder` and
  `MediaStatusBuilder` are gone: a status builder is
  `AssetViewSkin(status: (context, state, stock) => ...)`.
- **Breaking:** `ContentView` is `AssetView`, and its helpers follow:
  `AssetFrame` (with `AssetFrame$Picture`, `$StandIn`, `$Surface`),
  `AssetPicture`, `AssetStatusOverlay`. The view of one asset cache binding
  is named by the core's own vocabulary (`AssetCacheScope`, `AssetPreset`,
  `AssetBinding`); no alias is kept.
- One shimmer band across the screen: `OutlineLook.sweep` is the span the
  highlight crosses, in the paint's coordinates. `ContentView` passes the
  screen, so outline previews side by side draw one band, not one per cell.
  A surface that paints outlines itself passes its own screen span.
- `ImageCodecDecoder` reports data it cannot decode whose first bytes are an
  SVG document as `DecodeFailure.unsupported`, so a vector decoder
  registered as the still kind's fallback draws it. A still is handed to its
  fallback even when it has a stored derived preview.
- `MediaKind.vectorImage`: a resolution-independent still (SVG), decoded by
  the decoder a host registers for it (`mpx_svg`); the pipeline treats it as
  a still.
- Content rising over a view's outranking placeholder
  (`ContentView.placeholderUntil`) fades in over it and the kept stand-in,
  both opaque, instead of cross-fading with the placeholder; a viewer that
  opened from a thumbnail no longer dips toward its background.
- The asset cache, fetch and decode pipeline, playback clock, frame pool and
  texture seam, keyed by `MediaKey` (`remote`, `external`, `local`, with a
  stable, file-name-safe string form), with `MediaResolver` for bare keys.
  `MediaDescriptor` carries `MediaKind`, dimensions, byte size, duration, a
  thumbnail handle, `preview`, `streamable` and `silentLoop` (a GIF sent as
  video; `isGif` tells a GIF). `AssetProfile.copyWith`.
- Platform frame texture hosts (Android, iOS, macOS) on channel
  `dev.mpx.frame_texture`, native library `libmpx_frame_texture`.
  `AssetTextureLayer` composites a binding's texture as `ContentView` does.
- Decoders: `ImageCodecDecoder` for the engine's image formats.
  `DecoderRegistry.registerFallback(kind, decoder)` decodes, once, content
  the kind's decoder reports as `DecodeFailure.unsupported`. A fallback that
  draws a still ends the entry at `firstFrame`, final for its spec
  (`AssetProgress.bestReached`), and the still becomes the content's derived
  preview. `StillImagePaintable` is exported; `FakeDecoder(firstFrameOnly:)`
  and `DecoderContract.run(stillsOnly:)` cover such decoders.
- Fetched content: `FetchedContent.ranged` is read natively as it
  downloads; `FetchedRanged.landed` and `pause` let a decoder wait for more
  bytes and pause content no surface shows. `FetchedRanged` reports its
  bytes after its spec is final, so its completion reaches every spec, and
  `FetchedRanged.rest` reports a failed rest of the download as the
  content's failed transfer. The decoder that takes fetched content
  releases it, or the pipeline when no decode does (`FetchedFile` takes an
  `onRelease`).
- Downloads: `AssetBinding.transfer` (`AssetTransfer`: `none`, `waiting`,
  `receiving` in bytes, `awaitingUser(total, received)`, `failed`), reported
  through `AssetProgress.waiting`, `transfer` and `awaitingUser`. Byte
  reports reach listeners once per frame; an unknown total reads the
  descriptor's `byteSize`. A content has one transfer record whatever the
  spec, and one download runs per content: a spec attached while another
  downloads waits for it. The record keeps the most bytes any attempt
  reported; contents nobody holds keep it for the last 256 such contents.
  Transfer and fail reports after a final stage of streamed content count
  for the content's download.
- User downloads: `AssetBinding.download()` fetches the whole content
  (`AssetDemand.downloadRequested`, `FetchRequest.whole`) and goes on with
  no surface attached until it is whole, cancelled or failed; after a
  failure it retries. `cancelDownload()` stops the fetch and keeps the
  stages; it wins over `requestsDownload` and the policy and is remembered
  per key for the scope's life.
- `AssetBinding.requestsDownload` (`ContentView.requestsDownload`): a
  surface that is the user's request for its content (a viewer page)
  downloads it whatever the policy, without making it the user's download.
  When it goes or stops asking, a download nothing else wants stops and
  keeps its bytes.
- Outside readers: `AssetCacheScope.openOutsideReader(key)` returns an
  `AssetOutsideReader` (`report(received, total)`, `close()`), a lease per
  reader outside the cache (a platform player). Its bytes are the content's
  download while no spec runs one, stay after it closes, and complete the
  content when they are all of it. Readers count: one closing leaves the
  others.
- Auto-download: `AssetCacheScope(autoDownload:)` takes an
  `AutoDownloadPolicy` (default `always`) that answers `AutoDownload.now`,
  `prefix` or `manual` per descriptor and `AutoDownloadContext`, a host tag
  passed per attach (`attach(downloadContext:)`,
  `ContentView.downloadContext`; well-known `contacts`, `privateChats`,
  `groups`, `channels`). The most permissive attached tag wins and never
  enters the cache key. Held-back content fetches only its stand-ins (and a
  4 s head for `prefix`). The answer is kept per content until the policy,
  the tags or the descriptor change. `AssetDemand` has `downloadContexts`
  and `autoDownload`; `FakeAutoDownloadPolicy` is in `testing.dart`.
- Loading stages: `AssetStage.preview` sits between `none` and
  `placeholder`. The pipeline decodes a descriptor's raster preview beside
  the fetches, blurred once with `PreviewBlur` (`AssetPipeline.previewBlur`,
  `MiniThumbnail.decode`), keeps decoded previews
  (`AssetPipelineLimits.decodedPreviews`, 256), and draws an outline
  preview (`SvgPathData`, `OutlinePaintable`, `OutlineShimmer`,
  `OutlineLook`) through `AssetBinding.paint(outline:)` and
  `paintStandIn(outline:, contentOpacity:)`.
  `ImageCodecDecoder.thumbnailBlur` (`ThumbnailBlurRule`) blurs small
  thumbnails per platform. `AssetBinding.descriptor` reads what the
  producer reported (`AssetProgress.describe`); `AssetCacheScope.know`
  hands one over before an attach.
- Previews: `PreviewStore` (`AssetPipeline.previews`; `FakePreviewStore`,
  `PreviewStoreContract`) keeps a derived preview per content, made from its
  first decoded frame (at most 40 px PNG) when the descriptor has none.
  Vector animations derive none.
- `MediaLoadingStyle` (`stages`, `badge`; `$Android`, `$IOS`, `$Desktop`,
  `forPlatform`, `copyWith`) and `MediaLoadingStyleScope`, resolved from the
  theme's platform, with a host override and `MediaStatusBuilder`.
  `MediaStageStyle` sets how `ContentView` rises through the stages;
  `ContentView.loadingStyle` overrides it. Content fades in at its size on
  every platform (`contentScaleIn` 0); a host may set a scale-in. `ClearPlaceholder` is the
  scope's default placeholder; an untinted `RectPlaceholder` paints
  nothing.
- Status control: `MediaStatusControl`, the round control over media
  (disc, progress arc, download / cancel / play / pause, or a spinner),
  driven by a `MediaStatus` or a binding (`MediaStatusControl.binding`,
  `MediaStatus.forTransfer`). It keeps its style's size in any box.
  `MediaStatusStyle` (`$Android`, `$IOS`, `$Desktop`, `copyWith`) holds each
  platform's geometry and motion. `MediaStatusPainting` (`spinnerArc`,
  `progressArc`, `spinnerSweepDegrees`, `paint`, `faded`; `MediaStatusArc`)
  draws the disc, arc and spinner on a canvas.
- Badge: `MediaBadge` shows a video's duration (counting down while it
  plays), "GIF", or the size while it downloads ("1.2 / 4.5 MB", "NN%" when
  narrow) or waits for the user; `MediaBadge.binding` reads a binding.
  `MediaSizeFormat`, `MediaBadgeStrings` and `MediaBadgeStyle` per
  platform. It and the compact status control sit inside the picture as
  the view's fit shows it: the picture a contain fit letterboxes, the box a
  cover fit fills.
- `ContentStatusOverlay` lays a binding's status control and badge over any
  child. `ContentView` uses it through `status` (`MediaStatusMode`: `none`,
  `arc(radius)`, `control(playAction:)`, `compact`), `badge`, `onPlay` and
  `statusBuilder`; a streamable video that is not local shows play in the
  centre and a compact download in the corner. `placeholderUntil` lets the
  view's placeholder outrank stand-ins up to a stage.
- `ContentView.pictureIn(root)`: the repaint boundary of a view's picture
  alone, under its controls (a viewer's origin frame). `ContentPicture`
  marks it when a surface has more than one view.
- Round video: `AssetPresets.round(diameter:, devicePixelRatio:, profile:)`
  and `AssetPreset.isRound`. A round `ContentView` enlarges its stand-ins
  (`MediaStageStyle.roundPreviewScale`) and sizes its control by
  `MediaStatusStyle.roundVideoDiameter`; `ContentView.underlay` fills the
  picture's rounded area until the content fades in.
  `MediaStatusStyle.roundBufferingDelay` sets the host's spinner delay.
- `AssetProfile.cornerRadius` rounds the picture as a contain fit places it
  (`roundedArea`); a texture layer is clipped to it from its first frame.
- Animation: `AssetPresets.animation` decodes at one size whatever the box,
  so a thumbnail and its fullscreen copy share one playback.
  `AssetCacheScope.playbackPosition`, `seekPlayback` and `holdPlayback`;
  `AssetPaintable.pictureSize` and `AssetCacheScope.pictureSizeOf`.
- Visibility: a playing `ContentView` measures itself after a frame in
  which something may have moved it (and once a second), and stops while no
  viewport shows it or no parent paints it. `ViewportVisibility.of` gives a
  box's visible rectangle, share, centre distance and viewports away.
- Feed inputs: `AssetBinding.visibleFraction` with
  `AssetProfile.advanceFloor`; staged preloads (`AssetCacheScope.preload`,
  `AssetPreloadStage`, `FetchRequest.prefix`); `meteredNetwork` and
  `thermalStress` pause layers through `PlaybackActivity`.
  `AssetCacheScope.holdBackground(except:)` and
  `AssetProducer.holdPreloads` hold other surfaces and preload work.
- `AssetFetcherContract` watches the failing fetch before awaiting the
  served one.

## 0.0.1

- Initial package skeleton.
