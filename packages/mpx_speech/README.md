# mpx_speech

Optional speech recognition for mpx, on the device. So far it has the engine,
the models, the choice of the language, and the sound at the right rate. The
recognisers over them are not in it yet.

## Install

Not published yet. Depend on it from git:

```yaml
dependencies:
  mpx_speech:
    git:
      url: https://github.com/itsezlife/mpx.git
      path: packages/mpx_speech
```

## Models

`SpeechModelStore` implements `mpx_core`'s `SpeechModels`: a list of languages
to show in settings, with downloads that pause, go on and update.

```dart
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/mpx_speech.dart';

final models = SpeechModelStore(
  // A directory of its own. On the web, the name of a cache.
  storage: SpeechModelStorage('${support.path}/speech'),
  // What automatic downloads go by.
  conditions: () => SpeechFetchConditions(
    network: isMetered ? SpeechNetwork.metered : SpeechNetwork.unmetered,
    isSavingPower: isSavingPower,
  ),
);

models.state.addListener(show);
models.download(const SpokenLanguage('en'));
```

- A download that breaks goes on where it was, also after a restart
- Every file is checked against its SHA-256; a wrong one is deleted
- A model serves several languages. Deleting one deletes them all
- The old revision of a model works until the new one is in
- `SpeechFetchPolicy` says what is fetched without being asked for.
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
if (await engine.checkAvailability() case TinyasrAvailable(:final version)) {
  // SpeechModelStore(engineVersion: version, ...)
}
```

- Live speech begins at once; a recording gives way to it
- One recogniser is in memory. It leaves a minute after the last use, or when
  the system warns that memory is short
- An engine that broke down is replaced for the next turn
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
