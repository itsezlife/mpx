# mpx_core

Media core for Flutter: media keys, an asset cache with a fetch and decode
pipeline, a playback clock, budgets and platform texture hosts.

## Install

Not published yet. Depend on it from git:

```yaml
dependencies:
  mpx_core:
    git:
      url: https://github.com/itsezlife/mpx.git
      path: packages/mpx_core
```

## Usage

```dart
import 'package:mpx_core/mpx_core.dart';

final decoders = DecoderRegistry()
  ..register(MediaKind.still, const ImageCodecDecoder())
  ..register(MediaKind.animatedImage, const ImageCodecDecoder());
final pipeline = AssetPipeline(fetcher: myFetcher, decoders: decoders);
final scope = AssetCacheScope(producer: pipeline);

pipeline.know(
  const MediaDescriptor(key: MediaKey.remote('42'), kind: MediaKind.still),
);

// In the widget tree:
AssetCacheProvider(
  scope: scope,
  child: AssetView(
    content: const MediaKey.remote('42'),
    preset: AssetPresets.square(
      extent: 64,
      devicePixelRatio: 2,
      profile: const AssetProfile(),
    ),
  ),
);
```

`myFetcher` is the host's `ContentFetcher`; the `mpx` package fills it from
`http_bytes_cache`.

## Features

- `MediaKey` and `MediaDescriptor`: media identity, never a URL.
- `AssetCacheScope`: staged readiness, byte-budgeted LRU, sibling stages.
- `AssetPipeline`: resolve, fetch and decode with priority lanes and
  cancellation.
- `PlaybackClock` with pause layers, fps caps and background holds.
- Feed inputs: visible fraction with an advance floor, staged preloads
  (metadata, a prefix in seconds, first frame) ordered by distance, network
  and thermal inputs that hold preloads back.
- Frame pool (`frame_pool.dart`) and platform texture hosts on Android, iOS
  and macOS.
- `ImageCodecDecoder` for the engine's image formats, stills and animated
  WebP / GIF.
- Core seams between optional packages: `TrackedTransfers` (tracked
  downloads and uploads per key, `ContentFileLease`), which an
  `AssetCacheScope` takes for the downloads of surfaces with a status
  control, and `MediaPreparation` with its values (`PreparationInput`,
  `PreparationIntent`, `CompressionPreset`, `PreparedMedia`; `VideoOutput`
  for what a compressed or edited video comes to) and their
  stored form, `PreparationInputCodec`, `PreparationIntentCodec` and
  `PreparedMediaCodec`.
- `EditRecipe`: every edit of a picture or a video as one value over the
  untouched original (geometry, adjust, paint, entities, cutout, video), with
  `EditRecipeCodec` and `RestoredRecipe` to store and restore it, and
  `ExportSettings` and `OutputSpec` beside it.
- Seams for an editor: `PixelEncoder`, `VideoSurface`, `VideoFrameReader`,
  `VideoEffectChain` and `SubjectSegmenter`.
- `SoundArbiter`: claims, verdicts and one table of who interrupts whom, for
  everything in an app that sounds or records.
- `RaiseDetector`: the phone raised to the ear, for what plays and for a
  conversation where raising it starts something.
- `SoundDeviceLayer`: on Windows and Linux, one mixed output, the choice of
  devices and the microphone's samples.
- `RecordSession`: the contract a record control draws, without a recorder.
- `RecordPreviewEngine`: what plays a recorded take before it is sent.
- `RecordGesturePolicy`: hold, slide, lock, click and keys as a pure function,
  with a preset per platform.
- Speech as seams: `ClipRecogniser` for a finished recording, `RecordRecogniser`
  for a live one, `SpeechModels` for the models on the device, `ClipSounds` for
  the sound of a clip. None of them is implemented here.
- `KeyboardLanguages`: the languages a user types in, that of the keyboard in use
  first, and when they change.
- Diagnostics events through `MpxDiagnostics.current`.
- Fakes and contract suites in `testing.dart`.

## The phone at the ear

```dart
final ear = PlatformEarSensors.detector(); // null where there is no ear
final arbiter = PolicySoundArbiter(
  policy: SoundPolicies.of(platform),
  hands: PlatformSoundHands.forPlatform()!,
  ear: ear,
  readInputs: readSwitches,
);

// While a conversation is in front, and the app is not hidden:
final surface = RaiseSurface(
  mayStart: () => composer.isEmpty,
  onRaised: (recordAfter) => startVoiceOrRecording(recordAfter),
  onLowered: cancelWhatHasNotStarted,
);
ear?.enter(surface);
ear?.leave(surface);
```

An Android app declares `android.permission.WAKE_LOCK`, or the screen stays on at
the ear. Its activity calls `setVolumeControlStream(STREAM_VOICE_CALL)` while a
sound is there, if the volume keys are to change it.

## The languages of the keyboards

```dart
final keyboards = PlatformKeyboardLanguages(); // one for the app
keyboards.addListener(() => searchEmojiIn(keyboards.value));
```

Android tells those of the keyboard app in use, iOS, macOS and Windows those of
the system's settings. A browser tells its own languages, which are no keyboards',
and Linux nothing: fall back on the app's language. On iOS the package's privacy
manifest declares the reason for reading them (`54BD.1`): the app has a text field
and changes what it shows by them, and neither they nor what is made from them may
leave the device.

`mpx_capture`'s example reads them on a device. It installs the example anew:

```shell
cd ../mpx_capture/example
flutter test integration_test/keyboard_languages_test.dart -d <device>
flutter test integration_test/keyboard_languages_test.dart -d <device> \
  --dart-define=LANGUAGES=en,ru --dart-define=SWITCH=true # go over to the other by hand
```

## Docs

- [Spec](../../docs/spec.md)
- [Package topology (ADR 0001)](../../docs/adr/0001-package-topology.md)
- [The sound arbiter (ADR 0015)](../../docs/adr/0015-sound-arbiter.md)
- [Media core and decoders (ADR 0003)](../../docs/adr/0003-media-core-and-decoders.md)
