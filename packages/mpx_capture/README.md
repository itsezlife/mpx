# mpx_capture

Optional media capture for mpx: compression before send against a shared preset table, media preparation by a per-platform policy, a live camera session with a minimal capture surface, round video messages, voices, and capture output kept in the bytes cache.

## Install

Not published yet. Depend on it from git:

```yaml
dependencies:
  mpx_capture:
    git:
      url: https://github.com/itsezlife/mpx.git
      path: packages/mpx_capture
```

## Usage

```dart
import 'package:mpx_capture/mpx_capture.dart';
// CompressionPreset, PreparationInput, PreparationIntent and PreparedMedia
// are mpx_core's.
import 'package:mpx_core/mpx_core.dart';

const transcoder = PlatformTranscoder();
final source = await transcoder.probe(pickedPath);
final offered = CompressionPreset.offeredFor(source.dimensions);

final job = transcoder.compress(
  TranscodeRequest(
    sourcePath: pickedPath,
    outputPath: '${tempDir.path}/send.mp4',
    preset: CompressionPreset.medium,
  ),
);
job.progress.listen((p) => print('${p.bytesWritten} B, ${p.fraction}'));
final output = await job.output; // or job.cancel()
```

### Media preparation

One call per picked item before upload, two at a time and videos one at a time
(`PreparationPolicy.videoConcurrency`), off the UI isolate:

```dart
final preparer = MediaPreparer(
  codec: const PlatformPreparationCodec(),
  transcoder: const PlatformTranscoder(),
  outputDirectory: tempDir.path,
);
final policy = PreparationPolicy.forPlatform(defaultTargetPlatform);

final job = preparer.prepare(
  PreparationInput(path, mimeType: 'image/jpeg'),
  const PreparationIntent.photo(highQuality: false),
  policy,
);
job.progress.listen((fraction) => print(fraction));
final prepared = await job.result; // or job.cancel()
// prepared.path, .isOriginal, .dimensions, .thumbnail, .mimeType ...
```

A video goes `PreparationIntent.video(preset: ...)`, with the steps the
policy offers (`policy.offeredPresets(source)`) and its default
(`policy.defaultPreset(source, remembered: ...)`; the host remembers the
user's choice); `PreparationIntent.file()` keeps the bytes and makes a
thumbnail only.

### Edited videos

A video with `PreparationInput.edits` (an edit recipe, its overlay image and
the export settings, `mpx_core`) comes out with them applied, in the pass that
compresses it, on Android, iOS and macOS:

```dart
final job = preparer.prepare(
  PreparationInput(path, edits: edits),
  const PreparationIntent.video(preset: CompressionPreset.medium),
  policy,
);
```

- The step is `edits.settings.videoStep`, then the intent's preset, then the
  source's own size and bitrate.
- Applied: trim, mute, crop, free angle, quarter turns, mirror, colour changes
  (`VideoTone.support` names the tools), the overlay, what moves
  (`edits.motion`).
  The result is SDR, at no more than 59 frames a second.
- When only the end is trimmed or the sound removed and the H.264 source fits
  the step, its samples are copied. A trimmed start is always encoded: a copy
  would keep the cut frames in the file, hidden but readable.
- Edits that cannot be applied fail with `PreparationFailed.unsupportedEdits`,
  never sent without them: any on Windows, Linux and the web; a colour
  tool for stills and a cutout everywhere. A file of theirs that is gone or
  damaged fails with `missingFile` or `damagedFile`.
- A photo whose `edits.motion` has a `picture` becomes a short video without
  sound, with `PreparationIntent.photo()` too: look at the result's `kind`.
- The recipe's cover is a still of its own and is left to the host.

A host that hands preparation to a user such as a publish job passes
`CaptureMediaPreparation(preparer: preparer, policy: policy)`, which is
`mpx_core`'s `MediaPreparation`: the limits then hold for every caller, and
the thumbnail is written as a file beside the outputs
(`prepared.thumbnailPath`).

| Policy | Still long side (HQ) | JPEG (HQ) | Thumbnail | Video |
| --- | --- | --- | --- | --- |
| `$Android` | 1280 (2560) | 80 (99) | 90 px at 55 | 432 / 640 / 848 / 1280 by the long side (> 1280: four, > 854: three, > 640: two, else one); default the remembered step, at most 848; 1000 MB or more not compressed |
| `$IOS` | 1280 (2560) | 60 (60) | 320 px at 40 | 480 to 1920 clamped to the source; default the remembered step, else 848 |
| `$Desktop` | 1280 (2560) | 87, progressive | 320 px at 87 | none |
| `$Web` | 2560 | 92, or 90 for PNG / BMP over 2 MB | poster 720 px at 90 | none |

`$Desktop` keeps an original JPEG of at most 4 bits per pixel that needs no
downscale. `$Web` keeps the original unless it is past 2560 px, a PNG or BMP
over 2 MB, or not a JPEG, PNG, BMP or GIF, and encodes again at 90 a result
over 6 MB. Animated stills always go as they are. Android writes baseline
JPEGs only. On the web `WebPreparationCodec` takes object URLs of the picked
blobs as paths and answers outputs in memory (`PreparedMedia.bytes`):
`createImageBitmap` decodes and resizes, `OffscreenCanvas` encodes, both off
the main thread; pass `PreparationInput.byteSize` there.

### Rendered pixels

`PlatformPixelEncoder` is `mpx_core`'s `PixelEncoder`: it turns pixels the
engine drew into a file, which the engine cannot do for a JPEG. An editor
takes it to save a still.

```dart
const encoder = PlatformPixelEncoder();
final encoded = await encoder.encode(
  await PixelImage.read(image), // a ui.Image
  format: encoder.formatFor(StillFormat.webp), // PNG where there is no WebP
  alpha: true,
  outputPath: '${tempDir.path}/sticker',
);
```

JPEG and PNG everywhere; WebP on Android and in browsers that write it. iOS
and macOS have no WebP encoder. Windows and Linux encode in Dart on an
isolate of their own.

### Camera session

A live camera a host shows small (a grid's camera slot) and hands to a
full-screen capture surface without a restart:

```dart
const sessions = PlatformCameraSessions();
final session = await sessions.open(frameRateCap: 30); // asks for access
// session.value.value.state: available, denied or failed

// The small preview; the host pauses it when it is off screen.
CameraPreview(session: session);
await session.pause();
await session.resume();

// Full screen: tap for a photo, hold for a video.
await CameraCaptureSurface.show(
  context,
  session: session,
  labels: const CaptureSurfaceLabels(
    close: 'Close', shutter: 'Shutter',
    switchCamera: 'Switch camera', flash: 'Flash',
  ),
  outputDirectory: tempDir.path,
  cache: CaptureCache(store: store), // shots land under MediaKey.local
  onCaptured: (shot) => print(shot.key),
);
await session.dispose();
```

One camera owner per process: a second `open` takes the camera over and
the first turns `closed`; a round video recording takes it over the same
way (the session closes), and a session opened during a recording fails
the recording with `CaptureFailed` (taken over) and deletes its file. The surface lifts the session's frame-rate cap while
it shows and restores it on close; `CaptureKinds` limits it to photos or
videos. The preview mirrors a front camera; captures are never mirrored.
iOS records without sound during a call.

A photo taken with the device a little askew carries the turn that levels it
(`shot.output.levelAngle`), which a photo editor takes as the crop's suggested
angle; it is null for a level photo and for a video.

### Round video

```dart
const recorder = PlatformRoundVideoRecorder();
if (!await recorder.requestPermission()) return;
final recording = await recorder.start(
  outputPath: '${tempDir.path}/round.mp4',
  config: const RoundVideoConfig(), // 384 px, ~1 Mbps, 30 fps, 64 kbps, 60 s
);
// In the tree: RoundVideoPreview(recording: recording)
await recording.pause();
await recording.resume();
await recording.switchCamera();
final output = await recording.stop(); // or recording.job.cancel()
```

The recording finishes by itself at `RoundVideoConfig.maxDuration`. Paused
time is cut out of the file. The front camera is mirrored in the preview and
in the file, the back one never (`mirrorsFront`).

`setTorch` turns the light of a camera that `hasTorch`, `setZoom` brings it
nearer. Where an Android device can, both cameras stay open and a change takes
the other's next frame; elsewhere the last picture blurs, in the file, until the
other one gives frames (`RoundVideoConfig.change`). The output has the first
picture (`CaptureOutput.cover`), and the texture keeps the last one for
`holdsPicture` after the end, for a skin that still moves it. On Android a camera
that opens with black frames is shown and recorded from its first picture on,
`longestBlack` later at the latest.

### Voice

```dart
final recorder = CodecVoiceRecorder(
  hand: hand, // a PcmCaptureHand: the platform's microphone
  codec: codec, // mpx_core's OggOpusCodec, from an optional package
  arbiter: arbiter, // the app's SoundArbiter
  policy: VoiceRecordPolicy.of(SoundPlatform.android),
  readInput: () => soundPolicy.routes.inputOf(readInputs()),
);
if (!await recorder.requestPermission()) return;
final recording = recorder.start(outputPath: '${tempDir.path}/voice.ogg');
await recording.started; // or a CaptureRefused, when a call is on
// recording.state: the phase, the time, the level from 0 to 1
await recording.pause();
await recording.resume();
final output = await recording.stop(); // or recording.cancel()
// output.path, .duration, .waveform
```

A call or a lost microphone pauses the recording and loses nothing of it
(`state.value.pause` says which). `start(onto: take)` goes on after the kept part
of an earlier take, in a new file. A `PcmProcessor` stands between the
microphone and the encoder; none is built in.

| Platform | The `PcmCaptureHand` | State |
| --- | --- | --- |
| Windows, Linux | `SoundDeviceCaptureHand(desktopSoundHands.layer)` | not heard: run on silent devices only |
| Web | `WebCaptureHand.create()`, null elsewhere | run in Chrome with a made-up device; Safari and Firefox not tried |
| Android, iOS, macOS | `PlatformCaptureHand.create()`, null elsewhere | not heard: run over silence on macOS, an iOS simulator and an Android phone; on the phone's real microphone for a few seconds |

A host takes the first there is:

```dart
final hand = WebCaptureHand.create() ??
    PlatformCaptureHand.create() ??
    SoundDeviceCaptureHand(desktopSoundHands.layer);
```

`PlatformCaptureHand` sets nothing of the app's sound. On iOS a microphone opens
only under a claim of the sound arbiter, and is the one the arbiter chose. On
Android `source:` picks what the microphone is tuned for. A microphone that is
unplugged as it records is a lost one, also where the system would go on with
another. With `isSilent: true` it opens none and gives silence, for tests.

On the web a voice is read by an audio worklet and encoded in the codec's
worker, neither on the page's thread. The package brings the worklet as an asset;
pass `worklet:` to serve it from a place of your own. The page has to be served
over HTTPS, or from the machine itself. A finished voice is an object URL.

### The record session

One per app: `mpx_core`'s `RecordSession` over the voice recorder. A record
control takes it as that type and needs nothing of this package.

```dart
final RecordSession session = CaptureRecordSession(
  voice: recorder,
  store: store, // keeps the take of an owner that left
  sender: sender, // takes a finished take
  rules: rules, // may start, may send, offers view once
  policy: RecordSessionPolicy.of(SoundPlatform.android),
  createPath: (kind) => '${tempDir.path}/${uuid.v4()}.ogg',
  lifecycle: WidgetsPlaybackLifecycleSource(),
);
```

| Policy | `android` | `ios` | `desktop` | `web` |
| --- | --- | --- | --- | --- |
| Shortest take | 700 ms | 500 ms | 1 s | 500 ms |
| Longest take | any | any | 100 min | any |
| Leaving | keeps the take; asks when locked | asks to pause, keeps the take | asks to discard | asks to discard |
| Out of sight | ends into the preview | ends into the preview | goes on | goes on |
| Cutting a voice | from any length, 1 s stays | from 2 s, 1 s stays | 200 ms stays | no |
| Cutting a round | as a voice | as a voice | no | no |
| After the permission prompt | press again | records if still held | records | records |

| Shortest round | 800 ms | 1 s | 200 ms | 500 ms |
| Longest round | 59.5 s, then the preview | 59.5 s, then the preview | 60 s, then the preview | 60 s, then the preview |
| First camera of a round | the last one used; at first the front one | the front one | the front one | the front one |
| Light of a round | the screen in front, the torch behind | the same; stays on when the camera changes | none | none |
| Pinch on a round | up to 4 times, goes back in 350 ms | as near as the camera comes, goes back at one speed | no | no |

The session deletes the files it has no use for; one that was sent is the
host's.

It records round videos where it is given a recorder for them:

```dart
final session = CaptureRecordSession(
  // As above, and:
  round: RoundTakeRecorder(
    recorder: const PlatformRoundVideoRecorder(),
    arbiter: arbiter,
    transcoder: transcoder, // cuts a trimmed round; null: no trim
    camera: memory, // a RoundCameraMemory over your settings
  ),
);
```

The camera's texture is in the phase (`LiveRecording.picture`), so a control
paints it without this package. `LiveRecording.camera` says whether it can be
changed, lit and brought nearer: `switchCamera`, `setFlash` and `zoom` (the
scale of a pinch; `endZoom` when the fingers let go) do it, and `longestOf` gives
the length of a full ring. The front camera's light is the screen
(`RecordCamera.lightsScreen`), which the skin and the host make bright; the
back camera's is its own. `RecordedTake.cover` is the first picture, for the
message it becomes. While it starts the phase already has the `camera`,
where the platform lists its cameras, and a `step`: draw nothing at
`RecordStartStep.asking`, when the system's question is up. A finished round cannot be recorded on
(`RecordPhase$Preview.canRecordOn`); a paused one can. Without `round` a round
video is refused: offer voices only.

A take is heard before it is sent where the host binds a player for it.
`mpx_player` has one:

```dart
final session = CaptureRecordSession(
  // As above, and:
  preview: RecordPreviewPlayer(
    engine: PlayerRecordPreviewEngine(
      backend: playerBackend, // whose sourcesOf gives PlayerSource.local
      keyOf: keyOfTake,
    ),
    arbiter: arbiter,
  ),
);
```

A control draws `RecordPhase$Preview.playback` and calls `playPreview`,
`pausePreview` and `seekPreview`. It draws handles where `trimRules` is not
null, and calls `trim`. While a finger is down it passes `settled: false`.
Without `preview` there is no `playback`, and a round has no picture in its
preview.

It dictates, and writes a voice down as it is recorded, where the host has a
recogniser. How that goes on each platform is `RecordSessionPolicy.speech`:

```dart
final session = CaptureRecordSession(
  // As above, and:
  speech: RecordSpeech(
    recogniser: recogniser,     // on the device, or a service
    sink: sink,                 // the text into the field, or sent
    accessFor: accessFor,       // not at all, beside a voice, instead of one
    languagesFor: languagesFor, // likeliest first
  ),
  dictation: DictationRecorder(
    hand: hand,
    arbiter: arbiter,
    readClaim: () => soundPolicy.arbitration.dictation,
    policy: VoiceRecordPolicy.android,
  ),
);
```

A control asks `session.dictationFor(owner)` and hands the answer to the
gesture policy; `none` means there is nothing to show.

A text waits for its last words, however late a model loads. The phase is then
`finishing` with a `speech` that says what the recogniser does. Draw it, and
offer `session.skipLastWords()`, which takes the text there is, beside
`session.cancel()`.

### Into the cache

The sender's own item plays at once from the store, before any upload:

```dart
final cache = CaptureCache(store: store); // the app's IBytesStore
final key = cache.mintKey();              // MediaKey.local(uuid), at start
final output = await job.output;
await cache.put(key, output);             // moves the file into the store

// After upload: the server key resolves to the same bytes, no copy.
await cache.alias(
  key,
  BytesCacheFetcher.cacheKeyOf(serverKey, FetchPart.content), // package:mpx
);
// Once the message is confirmed:
await cache.release(key);
```

The store keys the bytes by `CaptureCache.cacheKeyOf(key)`: the local key's
stable form, the same cache key the mpx fetch adapter uses for content; the
adapter's `cacheKeyOf` names the server key, so readers of the server key
find the aliased bytes. A store that keeps ranged resources takes the file in
one-megabyte pieces, as a complete ranged resource that a native player
streams from.

## Presets

| Preset | Max side | Video kbps | Audio kbps / channels |
| --- | --- | --- | --- |
| `tiny` | 432 | 750 | 32 / 1 |
| `veryLow` | 480 | 400 | 32 / 1 |
| `low` | 640 | 700 | 32 / 1 |
| `medium` | 848 | 1600 | 64 / 2 |
| `high` | 1280 | 3000 | 64 / 2 |
| `veryHigh` | 1920 | 6600 | 64 / 2 |
| `side480` | 480 | 750 | 32 / 1 |
| `side854` | 854 | 1000 | 64 / 2 |
| `side1280` | 1280 | 2600 | 64 / 2 |
| `side1920` | 1920 | 6800 | 64 / 2 |

`tiny` is offered by the Android preparation policy only;
`CompressionPreset.shared` holds the five after it. The `side` steps
(`CompressionPreset.bySide`) are an editor's on Android: their bitrate follows
the short side of the frame, and the table shows it for 16:9.
H.264 High with a keyframe every second, AAC audio, MP4 out. The output
bitrate never exceeds the source's, and the frame is never scaled up. An
H.264 source that would not change is remuxed instead of re-encoded
(`CaptureOutput.reencoded` is false). A compressed file, re-encoded or
remuxed, is dated at the compression and carries nothing of where, when
or on what the source was shot: no location, no capture date, no device
make or model. It keeps its orientation, and on Android its capture frame
rate. A re-encoded still carries no EXIF. What goes as it is (a video with
no preset, a file, a still the policy keeps) keeps its metadata, location
included.

## Output and progress

- `CaptureProgress.bytesWritten` grows while the file is written;
  `fraction` is the encode position over the duration.
- The last report carries `finalSize` and `headerRewritten`: whether the
  head of the file changed after it was first written. The MP4 writers
  move the index to the front at the end, so an uploader that started on
  the growing file sends the head again.
- `CaptureJob.cancel()` stops the job and deletes the file; `output` then
  fails with `CaptureCancelled`. A source that is not a video fails with
  `CaptureFailed`.

## Platforms

| Platform | Compression | Camera session | Round video |
| --- | --- | --- | --- |
| Android (API 24+) | Media3 Transformer | CameraX Preview, ImageCapture, VideoCapture | CameraX preview through a GL stage into MediaCodec, MediaMuxer |
| iOS 15+, macOS 12+ | AVAssetReader into AVAssetWriter; an export session for a remux | AVCaptureSession, a photo output, AVAssetWriter | AVCaptureSession into AVAssetWriter |

One compression runs at a time; jobs started together queue. On a Mac the
first camera counts as front, a second one as back.

## Permissions

Compression and preparation need none. The camera session needs the
camera, and the microphone to record sound; `open` asks for both and opens
`denied` without the camera. Round video needs the camera and the microphone;
`requestPermission()` asks for both, and `start` fails with
`CapturePermissionDenied` without them. A voice needs the microphone alone, and
only `requestPermission()` asks for it. The host declares them:

**Android**: the package's manifest declares `CAMERA` and `RECORD_AUDIO`
(and the camera as an optional feature); they merge into the app's
manifest, nothing to add. `requestPermission()` asks through the plugin's
activity.

A recording that goes on out of sight needs a foreground service of the
microphone type, started while the app is in sight. The package has none; a host
that wants it declares its own:

```xml
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MICROPHONE" />
<!-- In <application>: -->
<service
    android:name=".RecordingService"
    android:exported="false"
    android:foregroundServiceType="microphone" />
```

The presets of the phones end a recording into its preview when the app goes out
of sight, which needs no service.

**iOS and macOS** (`Info.plist`):

```xml
<key>NSCameraUsageDescription</key>
<string>Records round video messages.</string>
<key>NSMicrophoneUsageDescription</key>
<string>Records voice messages and the sound of round video messages.</string>
```

**macOS** sandbox entitlements (`DebugProfile.entitlements`,
`Release.entitlements`):

```xml
<key>com.apple.security.device.camera</key>
<true/>
<key>com.apple.security.device.audio-input</key>
<true/>
```

## Testing

`package:mpx_capture/testing.dart` has `FakeTranscoder`,
`FakePreparationCodec`, `FakeCameraSessions`, `FakeRoundVideoRecorder`,
`FakePcmCaptureHand`, `FakeVoiceRecorder` and their contract suites. The example app runs
them against the platform:

```shell
cd example
flutter test integration_test/transcoder_test.dart -d macos
flutter test integration_test/capture_cache_test.dart -d macos
flutter test integration_test/pixel_encoder_test.dart -d macos
flutter test integration_test/video_edit_test.dart -d macos
flutter test integration_test/moving_overlay_test.dart -d macos
flutter test integration_test/edited_still_test.dart -d macos # with mpx_editor
flutter test integration_test/round_video_test.dart -d macos # asks for access
flutter test integration_test/round_facts_test.dart -d macos # opens no camera
flutter test integration_test/voice_capture_test.dart -d macos # over silence without access
flutter test integration_test/voice_after_sample_test.dart -d <iPhone> # with mpx_cues
```

`voice_capture_test.dart` takes `--dart-define=MICROPHONE=` with `ask`, `real` or
`silent`. On an iOS simulator, grant access first, and let the Mac's own question
about the simulator be answered: until then no microphone opens there and the
system ends the app.

```shell
xcrun simctl privacy booted grant microphone dev.mpx.capture.mpxCaptureExample
flutter test integration_test/voice_capture_test.dart -d <simulator> --dart-define=MICROPHONE=real
```

## Docs

- [Spec](../../docs/spec.md)
- [Package topology (ADR 0001)](../../docs/adr/0001-package-topology.md)
- [Capture (ADR 0007)](../../docs/adr/0007-capture.md)
- [Library, intake, preparation and picking (ADR 0011)](../../docs/adr/0011-library-and-picking.md)
- [Voice recording (ADR 0017)](../../docs/adr/0017-voice-recording.md)
- [Bytes cache, local keys and alias (ADR 0002)](../../docs/adr/0002-bytes-cache.md)
