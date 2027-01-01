# Changelog

## Unreleased

- **Breaking**: the record session is over the new `RecordRecogniser` of
  `mpx_core`, whose changelog says how to move. It waits for last words without a
  limit, in the background too, and loses none to a model that loads late.
- **Breaking**: dictation and the live transcript are on for iOS, the desktop and
  the web where the host gives a `RecordSpeech`. Set
  `RecordSessionPolicy.speech` to `RecordSpeechPolicy.off` to keep them off.
- `VoiceRecorder.start`'s `onSound` gives the sound as it was heard, at once: on
  the desktop its beginning was silent and its end held back. Another
  implementation calls it before it shapes the file.
- The sound before the lock is no longer held by the session, and how much of it
  is kept has a limit (`RecordSpeechPolicy.keptBeforeLock`).
- On Android a round video begins with a picture: the black frames many cameras
  open with are neither shown nor recorded, so the preview, the cover and every
  loop are free of a black flash. `RoundVideoConfig.longestBlack` bounds the
  wait, `blackMs` of `RecordOp.cameraOpened` and `cameraChanged` tells it.
- On Android the front camera of a round video was turned left to right against
  the mirror. It is as in a mirror again, in the preview and in the file;
  `RoundVideoConfig.mirrorsFront` turns that off.
- A round video changes its camera without a black or frozen moment
  (`RoundVideoConfig.change`): both cameras stay open where an Android device can,
  else the last picture blurs into the next one. On iOS and macOS the next one
  fades in.
- A back camera has a light: `RoundVideoRecording.setTorch`,
  `RoundRecordPolicy.lightsTorch` and `keepsFlash`.
- A pinch brings the camera of a round nearer: `RoundVideoRecording.setZoom` and
  `RoundRecordPolicy.zoom` (`RoundZoomRules`).
- On Android a round video starts with the camera the last one was recorded with
  (`RoundRecordPolicy.remembersCamera`); give `RoundTakeRecorder(camera:)` a
  `RoundCameraMemory` to keep it over restarts.
- `CaptureOutput.cover`: the first picture of a round. Its preview texture keeps
  the last one for `RoundVideoConfig.holdsPicture`.
- `RecordOp.cameraOpened`, `cameraChanged` and `cameraZoomed` tell how long a
  camera took.
- A round video records on a Mac or an iPhone with a wireless microphone. It
  failed with "nothing was recorded" or had a wrong length.
- A take that is being sent when the session is disposed is kept in the host's
  store where the policy keeps takes, and forgotten there once it was sent after
  all. It was lost, or left a file behind.
- `VoiceRecordPolicy` has `waveformLength`, `waveformHeadroom` and
  `waveformFloor`.
- **Breaking**: `VoiceRecordPolicy.copyWith(startDelayAfterSound:)` and
  `RecordSessionPolicy.copyWith(longest:)` take functions, so that null can be
  set.
- `RecordOp`, category `record`: why a recording did not start, was lost, was not
  sent or not kept.
- `WebCaptureHand` leaves no uncaught error when the browser will not close its
  audio context.
- `FakePcmProcessor` in `testing.dart`.
- On iOS, in an app with a sound arbiter, the camera and the round recorder no
  longer change the app's audio session by themselves: whoever records sound
  with them files a `SoundClaim` first. `RoundTakeRecorder` does.
- `VoiceRecorder` records a voice into an Ogg/Opus file, asking for the
  microphone alone: pause and resume into one file, recording on after an
  earlier take, one level scale and a live waveform. `CodecVoiceRecorder` works
  over a `PcmCaptureHand`, the codec and the sound arbiter the host hands in;
  `VoiceRecordPolicy` has a preset per platform.
- `SoundDeviceCaptureHand`: the microphone on Windows and Linux, through the
  sound arbiter's device layer. Not heard yet: it ran on silent devices only.
- `PlatformCaptureHand`: the microphone on Android, iOS and macOS. It leaves the
  app's audio session, focus and routes to the sound arbiter. Not heard yet: it
  ran over silence on macOS and an iOS simulator, and not on a phone.
- `WebCaptureHand`: the microphone of a page, read by an audio worklet the
  package brings as an asset.
- `CaptureRecordSession`: `mpx_core`'s `RecordSession` over the voice recorder,
  with a `RecordSessionPolicy` per platform (shortest and longest take, leaving,
  the background, the permission prompt).
- The session records round videos where it is given a `RoundTakeRecorder`: the
  round recorder under a claim of the sound arbiter. `RoundRecordPolicy` has the
  limits and the encoding of each platform. The phase carries the camera's
  picture and what its buttons may do (`switchesCamera`, `lightsScreen`; a back
  camera has no light); a trimmed round is cut by the host's `Transcoder`. A finished round
  cannot be recorded on.
- A take is heard in its preview, and a round seen, where the session is given a
  `RecordPreviewPlayer` over a `RecordPreviewEngine`. `RecordPreviewPolicy` says
  what the end and a handle let go do; `RecordSessionPolicy.trim` and
  `RoundRecordPolicy.trim` say what may be cut on each platform.
- `RoundVideoRecorder.wouldAsk` and `listCameras`: whether the person is asked
  next, and which cameras there are, before one is open. A recorder of your own
  implements both; null where it cannot tell. The session tells them with
  `RecordPhase.starting`, a device with one camera offers no change, and "press
  again after the question" (Android) holds for the camera's question too.
- The session dictates and writes voices down where the host gives it a
  `RecordSpeech` and a `DictationRecorder`. On by `RecordSessionPolicy.speech`,
  for Android only.
- `VoiceRecorder.start` has `onSound`: the recorded sound as it goes into the
  file.
- A cancelled recording is no longer told as refused first.
- Testing: `VoiceRecorderHarness.loseDevice` may take its time.
- Testing: `FakeRoundVideoRecorder` can be driven by hand (a null `tick`,
  `record`, `opens`, `failNext`) and has a `textureId`.
- `CaptureRefused`: the sound arbiter did not give the microphone. Exhaustive
  switches over `CaptureException` need a case for it.
- An excerpt has no sound, which was made for nothing.
- iOS and macOS: a finished export lets go of its file and of the encoder. They
  were kept until the app ended, and each next export was slower.
- iOS and macOS: an edited video whose picture begins later than its sound is
  exported, black until its first frame; it used to fail.
- Android: an HDR video is encoded on devices whose shaders cannot read it, by
  the decoder from Android 12. Where there is no way, it fails with
  `unsupported` before it starts, and `SourceVideo.isEncodable` says so.
- Testing: `TranscoderHarness.lateSources` runs the contract over videos whose
  picture begins late.
- `PlatformPixelEncoder` writes rendered pixels as JPEG or PNG on every
  platform, and as WebP on Android and in browsers that have it: the
  implementation of `mpx_core`'s `PixelEncoder`.
- Edited videos on Android, iOS and macOS: `MediaPreparer` applies
  `PreparationInput.edits` while it compresses. Trim, mute, crop, free angle,
  quarter turns, mirror, colour changes and the overlay image are applied, HDR
  is reduced to SDR, and the thumbnail is of the chosen cover
  (`PreparationEdits.still`) or of the result's first frame. When no pixel changes
  and the start is kept the samples are copied. Elsewhere, and for a colour
  tool for stills or a cutout, the item fails with `unsupportedEdits`; with
  `missingFile` when a file of the edits is gone, and with `damagedFile` when a
  loop is not whole.
- What moves over a video (`PreparationEdits.motion`) is drawn into it on
  Android, iOS and macOS, and a photo that something moves over is prepared as
  a short video without sound: `PreparedMedia.kind` is then `video`, also for
  `PreparationIntent.photo`.
- Android: an HDR video that is compressed comes out as SDR H.264, edited or
  not. On a phone that encodes HDR it used to come out as HDR H.265.
- iOS and macOS: the first frame of an edited HDR video no longer flashes
  brighter than the rest (seen on a Mac).
- macOS: a compression in a sandboxed app no longer leaves a second file
  (`….sb-…`) beside its output.
- Android: a source's duration is its longest track's, so sound that goes on
  after the last frame is kept; `SourceVideo.frameRate` is read too.
- `TranscodePlan` is what a transcoder runs: a `CompressionPlan` and the
  edits. `TranscodeRequest` takes `edits`, and its `preset` may be null: the
  source's own size and bitrate. `SourceVideo` has a `frameRate`.
- `TranscodePlan` holds what moves over a video, or over a photo that becomes
  one: `moving`, `overlayAbovePath` and `picturePath`.
- **Breaking:** `SourceVideo`, `SourceCodec` and `CompressionPlan` moved to
  `mpx_core`; import them from there. `CompressionPreset.planFor` stays here.
- `CaptureVideoExcerpts` makes a short range of a video as its export would
  look (`TranscodeRequest.excerpt`). An export stops one that runs, and none
  starts while an export runs.
- `CaptureFailed` carries a `code`, `unreadable` unless given.
- Testing: `FakeTranscoder` applies edits to its plan, `plans` holds
  `TranscodePlan`s, and `TranscoderContract` checks edits
  (`TranscoderHarness.appliesEdits`).
- `CaptureOutput.levelAngle`: the turn that levels a photo taken with the
  device held a little askew, for an editor's crop to offer. Read from the
  gravity sensor at the shutter on Android and iOS, no permission needed; null
  for a level photo, a video, a device lying flat and on macOS.
  `FakeCameraSessions.levelAngle` sets it in tests.
- The camera follows the interface's orientation for the whole session.
  On Android the preview's target rotation used to be fixed when the camera
  bound, so a camera opened in landscape stayed landscape after the phone
  turned to portrait (and the reverse); it now takes every turn of the
  display, the half turns between the two landscapes included.
  `CameraSessionValue.quarterTurns` changes with it, and `CameraPreview`
  turns at once. On iOS the frames stayed portrait in a landscape
  interface; `quarterTurns` now reports the interface's turn there too.
- Photos are saved upright as the device is held at the shutter on Android
  (the accelerometer, snapped to a quarter with a few degrees of
  hysteresis; the display's rotation until it has read) and as the
  interface stands on iOS. Before, Android photos took the rotation the
  camera opened in and iOS photos were always portrait.
- A video keeps the orientation the interface had at its start. On Android
  the screen holds its rotation while it records and turns again when it
  stops or the session closes; on iOS the file's track carries the turn.
- `focusAt` undoes the preview's turn: a tap focuses on the point under it
  in any orientation. Android used to meter at the shown point read as a
  point of the camera's own frames, which lie on their side in portrait.
- `FakeCameraSession.turnInterface` reports a turn of the interface, as a
  platform session does.
- A turn of the interface no longer shows the preview on its side for a
  few frames. On Android the turn reached Dart two or three frames after
  the new layout (the display listener, then the camera, then the event
  channel); it now leaves in the same layout pass that hands Flutter the
  new size, worked out from the display's rotation. iOS sends it straight
  from the scene's geometry change instead of through the session queue.
- `CameraSessionValue.interfaceLandscape`: the interface's shape the turn
  belongs to. `CameraPreview` shows its placeholder while the layout has
  the other shape, so a turn that still lands a frame late never draws
  the frames sideways. `FakeCameraSession.turnInterface` takes it as
  `landscape`; a value without it (null) is never covered.

- `MediaPreparer` makes its `outputDirectory` (and its parents) when it is
  missing, before each item writes. The platform encoders do not make
  folders (ImageIO on iOS and macOS, `FileOutputStream` on Android), so a
  host that named a cache subfolder it never made saw every encoded photo,
  thumbnail file and compressed video fail as `CaptureFailed`, which
  `CaptureMediaPreparation` reports as `unreadable`, though the source read
  fine. A host that made the folder sees no change.

- `CameraCaptureSurface.show` takes `exit`, asked as the route pops: a
  `CaptureSurfaceExit` of `morph` (back into the slot, the default and the
  close button's), `cut` (gone in the frame of the pop) or `slideDown` (the
  whole page down off the screen, 200 ms ease-in-out). A host that closes
  the surface because its shots were sent answers
  `CaptureSurfacePolicy.sendExit`: `cut` on `$Android`, `slideDown` on
  `$IOS`. Before, every pop morphed back, so a send looked like a cancel.
- `CameraCaptureSurface.counted`: the shots counter's numbers from the
  host (its selection by kind), asked again on each `shotSelection` change.
  Without it the counter counts the kept shots, as before.
- `CaptureSurfacePolicy` has a required `sendExit`; a host building its own
  policy names one.

- A compressed video no longer carries its source's location or device.
  On Android, Transformer copied the source's container metadata into
  the output: the `©xyz` location, XMP and every QuickTime key a camera
  wrote (location, make, model, software), so a video sent from a phone
  told its recipients where it was shot. The output now keeps only its
  orientation and capture frame rate, and a remux follows the same rule
  as a re-encode: it is dated at the compression too, where before it kept
  the source's dates. On iOS and macOS a remux (the export session) copied
  the source's location and capture date; it now writes the remux date
  only. A re-encode there never carried either. Stills are unchanged: a
  re-encoded still carries no EXIF, and one the policy keeps keeps it.
- A video re-encoded on Android no longer carries its source's capture
  dates (the `mvhd` creation time, a QuickTime creation date): the output
  is stamped at the encode, as the iOS and macOS writers already did.
  Before, Transformer copied them, and a gallery listed a copy of the sent
  video at the original's capture time, beside the original. A remux
  (nothing to re-encode) keeps them, as the source goes as it is. A
  re-encoded or downscaled still never carried EXIF on any platform; a
  still the policy keeps (a light JPEG on desktop) keeps its EXIF.
- `PreparationPolicy.videoConcurrency` (default 1, every built-in policy):
  videos prepare one at a time app-wide, beside `concurrency` (2) for all
  items; a video holds a slot of each and a still or file behind a waiting
  video goes ahead.
- `CaptureMediaPreparation`: `mpx_core`'s `MediaPreparation` over a
  `MediaPreparer` and a policy, so the limits hold for every caller. It
  writes the thumbnail as a file beside the outputs
  (`PreparedMedia.thumbnailPath`); `MediaPreparer.prepare` takes
  `thumbnailFile` for the same.
- Diagnostics: `PreparationOp` (category `preparation`: `queued`, `started`,
  `progress`, `finished`, `failed`, `cancelled`) through
  `MpxDiagnostics.current`. A failure carries its code
  (`CaptureException.failureCode`), never the error's text, which may
  name a path.
- `PreparationInput`, `PreparationIntent`, `CompressionPreset`,
  `PreparedKind` and `PreparedMedia` moved to `mpx_core`, which a host now
  imports them from; this package no longer exports them.
  `CompressionPreset.planFor` stays here, as the `CompressionPresetPlan`
  extension.
- `CameraCaptureSurface.show` completes when the page is gone, after its
  close transition, not at the pop: the page keeps building through the
  close. A host that frees what it handed the page when `show` returns
  (the strip's gallery) no longer frees it while the page still uses it.
- The system back waits while a photo is taken, as the close button, the
  switch and a dismiss drag already did: a burst then a back no longer
  closes the page under a photo still in flight. The page closes on the
  next back.
- The camera page's strip lists the host's album after the shots
  (`CameraCaptureSurface.gallery`, a lazy `CaptureStripGallery`), each item
  with its picture, a video's duration and its selection number
  (`galleryOrder`, `onGalleryToggle`). The route carries the host's asset
  cache for those pictures.
- The snapshot is blurred once into a picture of its own, so the turning
  card draws a plain image: a blur filter under the turn's perspective was
  drawn unevenly from frame to frame, flashing a flatter, sharper card. A
  switched camera's frames that come back while the card turns wait for the
  turn to end before they fade in, so they never turn with it.
- The switch and pause snapshot is read from the bare frames and shown
  through the turn, mirror and fit they had, so the card shows the crop the
  user saw (a raster of the fitted preview held the texture whole, a
  differently framed picture that jumped at the top and bottom).
- Android records the preview's own frames: a GL thread draws each camera
  frame into the Flutter surface and, while recording, into an H.264
  encoder (3.5 Mbit/s from 720 lines, 1.8 below; AAC 32 kbit/s), so a
  recording never changes the camera's session and the preview never
  stalls; the VideoCapture use case is gone and `prepareVideo` /
  `releaseVideo` have nothing to do there. A hold let go while its
  recording is still starting stops the recording once it has started.
- `CameraShot.thumbnailPath`: a lasting picture of each shot (a recording's
  poster, a photo's 240 wide PNG written beside it), so a camera page opened
  again draws the kept shots of an earlier one.
- `CameraSession.prepareVideo` / `releaseVideo`: the full camera page keeps
  the camera ready to record while it shows, so a recording starts on the
  running session (on Android the video use case is bound with the preview
  and photos in one session; binding it at the start closed and reopened
  the session and stalled the preview). The switch turn's perspective is
  four heights deep, so the turning card stays near the preview's size.
- The kept shots strip draws the usual cell (80 square, 6 apart, a
  recording's duration pill, the selection check and number;
  `shotOrder`, `onShotToggle`, `shotSelection`) with a picture of each
  shot: a photo's own, a recording's first frame
  (`CaptureOutput.posterPath`, a small JPEG the platform writes beside the
  video).
- A camera switch turns one card: while it turns, only the snapshot is
  drawn (the live frames under it, mirrored and shaped differently, no
  longer show at its edges).
- The kept shots under `$Android` (`shotsCounter`): with
  `CameraCaptureSurface(shots:, onShotsTap:)` and
  `CaptureSurfaceLabels.shotsCount`, a strip of 80 tiles at the bottom
  (`resultBuilder`) and a counter button ("3 PHOTOS") that opens them; the
  shutter row moves up 96.
- The capture surface closes with a vertical swipe: past 25 px the preview
  follows the finger and the controls fade (220 ms); released past a sixth
  of the height it closes from there into the slot, otherwise it comes back
  (250 ms, decelerating).
- Input guards: a camera switch asked for while one runs
  is ignored (until the new camera's first frame); the switch and close
  wait for a photo being taken; the flash icon swaps over 220 ms and taps
  meanwhile are ignored; `CameraCaptureSurface.show` opens one surface per
  session; under `$IOS` (`locksWhileSwitching`) every control waits for a
  switch. `FakeCameraSessions(photoTakes:)` and `FakeCameraSession.switches`.
- Android frames and photos take the screen's shape (16:9 unless the screen
  is within 0.1 of 4:3): preview 1280 wide, photos up to 1920 x 1080 from
  the back camera and 1280 x 720 from the front. A `CameraPreview` under
  another page no longer plays a switch made there when it shows again.
  The zoom knob is 12 across (16.7 pressed).
- `CaptureSurfacePolicy` (`$Android`, `$IOS`, `forPlatform`) on
  `CameraCaptureSurface(policy:)`. `$IOS`:
  - a Video / Photo mode control (`CaptureSurfaceLabels.videoMode` /
    `photoMode`); a 250 ms hold in photo mode moves to video and records;
  - flash off / auto;
  - lens buttons and factor zoom (pinch, a drag up from the recording
    shutter) up to 8×, back to 1× 0.3 s after a recording;
  - a focus crosshair with an exposure drag;
  - a shutter that turns into a red square while recording;
  - a red `MM:SS` timer;
  - close, flash, switch and modes fading while recording;
  - a photo blink;
  - a results strip (`resultBuilder`, `onShotRemoved`).
- Zoom factors, lenses and exposure on the camera session:
  `CameraSessionValue.zoomFactor` / `minZoomFactor` / `maxZoomFactor` /
  `lenses` / `exposure` / `hasExposure`, `CameraSession.setZoomFactor` and
  `setExposure`; `CameraZoom` relates the 0..1 zoom to factors. On iPhone the
  back camera is the virtual device that joins its lenses (1x the main
  lens); on Android the zoom is CameraX's ratio. A switch starts the new
  camera at 1x.
- The capture surface's zoom slider: 50 high, 126 above the bottom, shown
  (180 ms fade) whenever the zoom is used and hidden 2 s after; its knob
  drags the zoom, a tap on its track jumps there, minus and plus step a
  quarter over 180 ms. A held shutter dragged above its top zooms by the
  distance over 200, back to the widest when it comes down.
- `CameraSession.requestMicrophone` and `CameraSessionValue.microphone`
  (`MicrophoneAccess`): a grant mid-session gives the next recording sound.
  `CameraCaptureSurface.onVideoRefused` (`CaptureVideoRefusal`) tells the
  host of a hold on a surface for photos only and of a refused microphone;
  with `videoNeedsMicrophone` (default) a hold without the microphone asks
  for it and records nothing.
- A camera session lets the camera go while the app is hidden (another
  app may take it) and opens it again when the app shows, unless the host
  paused it meanwhile; a recording stops first, and the previews hold
  their last frame, blurred, until frames return.
- `CameraSession.capturePhoto(mirrorFront:)` saves a front camera's photo
  mirrored, as its preview shows it; `CameraCaptureSurface` does so by
  default (`mirrorFrontPhotos`). Videos stay unmirrored. The zoom returns
  to the widest after each shot. A hold records after 800 ms
  (`CameraCaptureSurface.holdToRecord`); a pressed shutter grows to 1.06.
  While recording, the flash and the switch slide out to their edge and
  fade (150 ms).
- `CameraSession.setZoom` (linear 0..1, `CameraSessionValue.zoom`) and
  `focusAt` (a point of the preview). The capture surface focuses where the
  picture is tapped (a closing ring), zooms with two fingers, and counts a
  recording's seconds in a pill at the top.
- `CameraPreview` covers a pause and a switch with the last frame the user
  saw, a small snapshot taken before the frames stop (80 px wide for a
  pause, 100 for a switch), blurred and never flipped; it fades out as the
  frames come back (180 ms after a resume, 120 ms after a switch).
  `CameraSessionValue.awaitingFrames`. The capture surface expands from the
  slot over 350 ms and collapses over 220 ms on an ease curve, its
  controls fading with it.
- Android: the camera session binds preview and photos only; the video
  use case and its encoder join when a recording starts and leave when it
  ends, so browsing with a live camera cell builds no encoder.
- A camera switch no longer shows the old camera's frames mirrored or
  turned as the new camera's: `CameraSessionValue.isSwitching` holds from
  the switch until the platform reports the new camera's first frame, and
  `CameraPreview` draws the frames as before, blurred and turning over,
  until then.
- `CameraSlotPreview`: the small preview of a camera session for a grid's
  camera slot (30 fps cap, pauses on the slot's signal, an allow-access
  state, unavailable sessions reported); `CameraCaptureSurface.show(from:)`
  expands from the slot over 350 ms on the same session: only the preview
  morphs; the controls are laid out at the whole screen and fade in after
  the expand (150 ms) and out before the collapse.
- `WebPreparationCodec`: still preparation on the web (object URLs in,
  JPEGs in memory out, `PreparedMedia.bytes`); `PreparationInput.byteSize`.
- Camera session: `CameraSessions.open` (one session per process) gives a
  preview texture, photos, videos, a camera switch, a flash mode, pause and
  resume, and a frame-rate cap for small previews; `CameraPreview` shows
  it; `CameraCaptureSurface` is the minimal full-screen camera (tap for a
  photo, hold for a video, switch, flash, close) that takes the running
  session over and gives it back without a restart, putting shots into the
  bytes store under `MediaKey.local`. `PlatformCameraSessions`: CameraX on
  Android, AVCaptureSession on iOS and macOS.
- One camera owner per process across camera sessions and round video:
  opening either takes the camera over from the other.
- `testing.dart`: `FakeCameraSessions`, `FakeCamera`,
  `CameraSessionContract` and `CameraOwnershipContract`.
- Media preparation: `MediaPreparer.prepare(input, intent, policy)` makes a
  picked item ready to upload (stills scaled and encoded, videos
  compressed or passed through, thumbnails, facts), two at a time, with
  progress and cancel. `PreparationPolicy.$Android`, `$IOS`, `$Desktop`
  and `$Web` hold each platform's sizes, JPEG qualities, thumbnails and
  video offers. `PlatformPreparationCodec` reads and encodes stills on
  Android, iOS and macOS.
- `CompressionPreset.tiny`: the 432 px step (at most 750 kbps), offered by
  the Android policy only. `CompressionPreset.offeredFor` keeps offering the
  five shared steps (`CompressionPreset.shared`).
- `testing.dart`: `FakePreparationCodec` and `PreparationCodecContract`.
- Android fixes from device runs: compressed files no longer carry a
  400 KB reserved head (the index goes at the end); a source that fits is
  remuxed; cancelling a recording returns once its file is deleted.
  `CaptureProgress.bytesWritten` is 0 while Android compresses.
- Round video on Android: frames stand upright when the camera writes its
  orientation into the buffer, and the microphone is timed on the camera's
  clock (sound was dropped after the device had slept).
- Compression before send: `CompressionPreset` (the shared size / kbps
  table and its plan), `Transcoder` with `PlatformTranscoder` (Media3
  Transformer on Android, AVAssetReader into AVAssetWriter on iOS and
  macOS), `CaptureJob` with `CaptureProgress` (bytes written, final size,
  header rewritten) and cancel.
- Round video messages on iOS and macOS: `RoundVideoRecorder` with
  `PlatformRoundVideoRecorder` (AVCaptureSession into AVAssetWriter),
  `RoundVideoConfig`, `RoundVideoRecording` (pause, resume, camera switch,
  stop) and `RoundVideoPreview`.
- Round video messages on Android: CameraX preview through a GL stage
  (centre square, upright, front camera mirrored) into a MediaCodec H.264
  encoder, AudioRecord into AAC, MediaMuxer; `CAMERA` and `RECORD_AUDIO`
  in the package manifest.
- Capture output into the cache: `CaptureCache` mints `MediaKey.local`
  keys, moves the output into an `IBytesStore` (in pieces, as a complete
  ranged resource, where the store keeps ranges), aliases the server key
  after upload and releases the local key on confirm.
- `testing.dart`: `FakeTranscoder`, `TranscoderContract`,
  `FakeRoundVideoRecorder`, `RoundVideoRecorderContract`.
- Example app that compresses a bundled clip and records a round video.

## 0.0.1

- Initial package skeleton.
