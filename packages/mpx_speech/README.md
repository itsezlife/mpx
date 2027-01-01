# mpx_speech

Optional speech recognition for mpx, on the device. It writes down recordings,
and live speech while it is said.

## Install

Not published yet. Depend on it from git:

```yaml
dependencies:
  mpx_speech:
    git:
      url: https://github.com/itsezlife/mpx.git
      path: packages/mpx_speech
```

## Usage

`DeviceSpeech` is everything in one. Make it with the app:

```dart
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/mpx_speech.dart';

final speech = DeviceSpeech(
  policy: DeviceSpeechPolicy.of(SoundPlatform.android),
  // A directory of its own. On the web, the name of a cache.
  storage: SpeechModelStorage('${support.path}/speech'),
  // What automatic downloads go by.
  conditions: () => SpeechFetchConditions(
    network: isMetered ? SpeechNetwork.metered : SpeechNetwork.unmetered,
    isSavingPower: isSavingPower,
  ),
  isHot: isHot, // a ValueListenable: the thermal state is serious or worse
  memoryWarning: memoryWarning, // a Listenable
  codec: LibopusCodec(), // Ogg/Opus voices, from mpx_opus
  sounds: clipSounds, // the sound of videos, where the platform reads it
  candidates: () => likelyLanguages,
  onError: log,
);

speech.recogniser; // hears recordings
speech.live; // writes down who speaks now, once the device is known
speech.models; // for a settings surface
```

Nothing is opened before `start()` or the first use. An engine that did not open
is tried again at the next use; on a device without one, recordings are refused
and `live` stays null. `DeviceSpeech.none()` is for a place where nothing can be
kept.

The parts are public too, and described below.

## Models

`SpeechModelStore` implements `mpx_core`'s `SpeechModels`: a list of languages
to show in settings, with downloads that pause, go on and update.

```dart
final models = SpeechModelStore(
  storage: SpeechModelStorage('${support.path}/speech'),
  policy: SpeechFetchPolicy.of(SoundPlatform.android),
  conditions: conditions,
  engineVersion: engine.version,
);

models.state.addListener(show);
models.download(const SpokenLanguage('en'));
```

- A download that breaks goes on where it was, also after a restart
- Every file is checked against its SHA-256; a wrong one is deleted
- A model serves several languages. Deleting one deletes them all
- The old revision of a model works until the new one is in
- A pause lasts until a person asks for the model again, also after a restart
- `SpeechFetchPolicy` says what is fetched without being asked for, and stops it
  when the network or the power changes.
  `SpeechFetchPolicy.whenAsked` is for a person who turned that off

Nothing is fetched before a person or a recogniser asks. The files come from a
public repository on Hugging Face, which sees the address they are fetched
from. They can also come from a server of your own, or from a
`SpeechModelSource` you write:

```dart
source: RepositoryModelSource(root: Uri.parse('https://files.example.org/')),
```

Use a directory the system does not clear, and leave it out of backups: the
files can be fetched again.

### On the web

Models are in the browser's Cache Storage.

- The page has to be secure (https or localhost). Elsewhere there are no models
- Safari 16.4, Chrome 80 or Firefox 113 are needed to unpack them
- The browser may delete them when space is short. Ask for
  `navigator.storage.persist()` if that matters; Firefox asks the person
- A page that is closed loses up to 1 MiB of a download
- A model is whole in memory for a moment when it has arrived
- Two tabs share a download. A tab shows what another one deleted or fetched
  after `refresh()`

## Recordings

`DeviceClipRecogniser` is the core's `ClipRecogniser`:

```dart
final recogniser = DeviceClipRecogniser(
  engine: engine, // see below
  models: models,
  policy: ClipHearingPolicy.of(SoundPlatform.android),
  codec: LibopusCodec(), // Ogg/Opus voices, from mpx_opus
  sounds: clipSounds, // the sound of videos, where the platform reads it
  candidates: () => likelyLanguages,
);

await for (final hearing in recogniser.hear(clip)) {
  switch (hearing) {
    case ClipHearing$Waiting(): // for its turn
    case ClipHearing$Downloading(:final download): // a model
    case ClipHearing$Hearing(:final text): // so far
    case ClipHearing$Heard(:final speech): // the text, its language and times
    case ClipHearing$Failed(:final reason): // a SpeechFailure
  }
}
```

One recording is heard at a time. Live speech interrupts it, and it begins anew
after that. It goes on for as long as somebody listens, so a host listens from
above the screen that shows it. `ClipHearingPolicy` has the waits and how often
the text is told.

## Live speech

`DeviceRecordRecogniser` is the core's `RecordRecogniser`, which a recording
session of `mpx_capture` writes with:

```dart
final recogniser = DeviceRecordRecogniser(
  engine: engine, // see below
  models: models,
  policy: LiveSpeechPolicy.of(SoundPlatform.android),
  lastHeard: lastHeard, // a LastHeardLanguage over your settings
  isKeyboardUp: () => isKeyboardUp,
);
```

It starts in the likeliest language. When another one is heard for certain it
writes everything anew, from the first word; the old text stays until then. Give
the likely languages with each recording, and let a person pick another one from
`LiveSpeech.languages`.

- A model that is missing is fetched while the sound is kept
- On iOS a model is fetched only for a language that was chosen, picked or
  heard, since what the keyboards tell may not leave the device. Otherwise the
  stage is `LiveSpeechStage.needsModel`: show a button that calls
  `pickLanguage` with its language
- The last ten minutes can be written anew. They take 19 MB at most
- Many voices at once, or a language the model does not write, have no end of a
  sentence. What is shown is committed after 12 s then, and the engine begins
  anew, so that its memory has a limit
- `LiveSpeechPolicy` has these rules and the rest, with a preset for each
  platform

## The engine

One for the app. Live speech and recordings share it by taking turns:

```dart
late final SpeechModelStore models;
final engine = SpeechEngine(
  policy: SpeechEnginePolicy.of(SoundPlatform.android),
  discard: (file) => models.discard(file),
  isHot: isHot, // a ValueListenable: the thermal state is serious or worse
  memoryWarning: memoryWarning, // a Listenable
);
// SpeechModelStore(engineVersion: engine.version, ...)
```

- Live speech begins at once; a recording gives way to it
- One recogniser is in memory. It leaves a minute after the last use, or when
  the system warns that memory is short
- An engine that broke down is replaced for the next turn. One that did not open
  is tried again at the next use, after three seconds
- `SpeechEnginePolicy` has the threads, the beams and every limit, with a
  preset for each platform

A host tells the heat and the memory warnings; without them those two rules do
nothing. `DeviceSignals` of `mpx` has the thermal state.

## Language

```dart
final router = SpeechRouter(
  catalogue: models.catalogue,
  candidates: SpeechCandidates.of(keyboards: keyboards, app: [appLanguage]),
  chosen: models.state.value.chosen,
  variants: models.variants,
);
final route = router.start(); // the model and the language to begin with
```

`LanguageWatch` says when to listen for the language while somebody speaks and
how sure to be. `SpeechLanguageRules` has all its numbers.

## Sound

`ClipResampler` and `LiveResampler` make 16 kHz of one channel from any rate,
block by block.

## Testing

`package:mpx_speech/testing.dart` has `FakeSpeechEngine`,
`FakeSpeechModelSource`, `FakeSpeechModelStorage` and
`SpeechModelStorageContract`.

## Docs

- [Speech (ADR 0020)](../../docs/adr/0020-speech.md)
- [Spec](../../docs/spec.md)
