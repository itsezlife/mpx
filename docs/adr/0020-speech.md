# ADR 0020: Recognition on the device

Speech becomes text behind seams of `mpx_core`: a recogniser of finished
recordings, one of live sound, a control of the models on the device, and the
sound of a clip as samples. A package of its own will implement them over an
on-device engine. A service implements the same seams without it.

**Status**: Proposed (2027-01-01; built: the seams, their fakes and contracts,
the record session over the live one and the sound of a clip, see
[Built as](#built-as-the-seams); the models, the language rules and the resamplers, see
[Built as: the package](#built-as-the-package). The engine is not built yet, so
no recogniser has run behind the seams)
**Relates to**: ADR 0017 (voice recording; its dictation is changed here), ADR
0016 (playback), ADR 0019 (the engine's client)

## Decided

| Concern | Decision |
| --- | --- |
| Seams | In `mpx_core`: a file recogniser beside `RecordRecogniser`, a control of speech models, a clip's sound as PCM. `RecordRecogniser` has languages, a state, committed and provisional words and typed failures |
| Package | `mpx_speech` implements them over the engine's client. No other package depends on it |
| Models | A source interface (list, bytes from an offset). The default is a built-in list of public files pinned by revision and SHA-256. Resume, check, unpack, keep and delete stand above it. Only the user deletes |
| Engine | One for the app, one recognition model in memory. Live speech comes first; files run one at a time and yield |
| Language | One per run. Live starts in the likeliest and hears everything again on a sure verdict; a file is identified first |
| Sound | Made 16 kHz mono on the recogniser's isolate. A round's sound comes from the system's decoder in `mpx_player`; Linux has none |
| Resources | One per-platform policy: threads, beam, unloading, memory, heat, power, silence |

## Built as: the seams

### Words

| Type | What it is |
| --- | --- |
| `SpokenWord`, `SpokenText` | The one word type of live speech, files and takes: start, end, and whether it is provisional. The flag is on the word, since a text joined from two runs may have an unfinished middle |
| `SpokenText.untimed` | The text of a recogniser without word times. A trim takes nothing from it |
| `SpokenText.ranges` | Where each word is in the text, in characters: the conversion for a reader that marks words that way |
| `SpokenLanguage` | A tag; case and `_` for `-` make no difference |
| `SpeechFailure` | Unavailable, no model (not fetched, or the fetch failed), language unknown, language not supported, too long, no speech, sound not supported, unreachable, too many, failed. Sound not supported, unreachable and too many are for a file or a service |

### A finished recording: `ClipRecogniser`

`hear(clip, language:)` is a stream of `ClipHearing`: waiting, downloading,
hearing with the text so far, then heard or failed. It never gives an error,
and cancelling it is letting go. `SpokenClip` lends its file when its turn
comes: a device reads the sound out of it, a service sends it as it is. Each
gets its decoders when it is made, so the seam carries neither samples nor a
codec. `refusalOf` answers at once what is known without trying; a host
chooses between two recognisers by it.

### The sound of a clip: `ClipSounds`

`supports(mimeType)` is the answer "not here", at once. `open` gives a sound
that is read in pieces, at the file's own rate and channels.

`PlatformClipSounds` of `mpx_player` is the implementation (2027-01-01).

| | Decoder | Read |
| --- | --- | --- |
| Android | `AMediaExtractor` and `AMediaCodec` | In pieces |
| iOS, macOS | `AVAssetReader` | In pieces |
| Windows | Media Foundation's source reader | In pieces |
| Web | `decodeAudioData` | Whole |
| Linux | None: `supports` is false | |

- **One small C interface for every system**, compiled by the package's build
  hook as its PCM path is, and called on an isolate of its own. The platform
  channel was the other way: this package has no plugin on Windows to reach by
  it, another isolate needs setting up for it, and nothing behind it can be
  tested without an app.
  Android's side uses the C face of the same two classes.
- **Zero is the file's zero.** What an encoder puts before it is left out, and a
  track that begins later has silence before it, so a word's time is the
  player's time. Windows leaves in what comes before zero (21 ms of one encoder,
  44 ms of Apple's), and Android 8 heeds no edit list at all, so the list is
  read by the package there and applied where the system did not. A browser
  may not put silence before: Chrome does not.
- **The rate and channels are those of the decoded sound**, known once its first
  piece is decoded: HE-AAC's track may say half the rate.
- **A read gives a second at most.** Closing waits for the read before it, and so
  never long.
- **The file's type is told, not guessed from its name**, since a cache's file
  has none. Apple's systems go by the name: there the file is read through a
  link that has one.
- **Windows loads its media libraries when asked**: an edition without them
  answers that it supports nothing.
- **The web's limit is memory**: 4 bytes a sample, 11.5 MB for a minute of one
  channel at 48 kHz, 230 MB for 20 minutes. Its rate is read out of the MP4's
  boxes, as a browser brings every sound to the rate it is asked for; other
  files come at 48 kHz.

### The models: `SpeechModels`

A state and commands without a widget. Files and languages are two lists, since
one file serves several languages: a person chooses languages, and what is
fetched and deleted are files. An update is its own entry, and the file that is
here serves until it is in. Detection is the same thing as no language chosen.

### Live sound: `RecordRecogniser`

It was a stream in and a stream out. It is an object now (`RecordListening`):
blocks are pushed, and there is one value to listen to (`LiveSpeech`: text,
stage, language, whether it was picked, the languages to pick from).

- **No queue in the session.** Blocks go to the recogniser from the first one,
  and it keeps them as it likes: 16 kHz integers and not 48 kHz floats. Before
  `begin` it recognises and fetches nothing and no sound leaves the device.
- **How much is kept is the policy's**: `keptBeforeLock` (10 min) and
  `longestWritten` (10 min on Android and the desktop). Sound after that is not
  given, and nothing after it: a gap would shift the time of every later word.
- **The blocks are as they were heard**, after the host's processor and before
  the recorder makes the beginning and the end silent and soft for the file. The
  tap was behind that step, where the desktop's first 0.4 s are silence and the
  last piece is held back.
- **A pause finishes the text.** It is told once the last sound of the pause was
  given.
- **Languages** come from the host at each start, likeliest first. A recording
  that goes on from its take begins with the language that was heard, and keeps
  one that was picked.

### How a text ends

The three seconds after which last words were given up are gone.

| What ends | What happens |
| --- | --- |
| A voice, into its preview | The preview is there at once. The last words come into it; `RecordPhase$Preview.speech` says what the recogniser does |
| A dictation, or a text sent or kept in place of a take | `finishing` with its `speech`: the text so far, and a model that downloads or loads. There is no limit to that |
| The person waits no more | `skipLastWords` sends or keeps what is there. `cancel` throws a dictation away, and puts a take back into its preview |
| The owner leaves the screen | The session is free, and the wait goes on without a phase. An owner that comes back to a take finds the wait again |
| A take is left with words to come | It is in the store at once, and again with its last words |
| The recogniser hangs | Ten seconds without a change while it listens are a failure (`stalledAfter`). Loading and downloading do not count, and neither does the time an app is suspended |
| The recogniser fails in the wait | A text that lacks its end is not sent unseen: a dictation's goes to the field, a take is in its preview again, and the phase is refused with the reason first |
| The app goes to the background | The words keep coming as long as the system lets it run. They were cut there |
| The session is disposed | What is there goes to the field, or stays with the take |

A tap on cancel is the only gesture a control's policy passes on in the wait. A
second tap on send, which comes easily, cuts no text short; skipping needs a
control of its own.

### By platform: `RecordSpeechPolicy`

| | Android | iOS | desktop | web |
| --- | --- | --- | --- | --- |
| A locked voice is written down | yes | yes | yes | yes |
| A slide turns a held voice into a dictation | no | no | no | no |
| The button dictates where no voice may be recorded | yes | yes | yes | yes |
| That dictation is locked from its start | no | yes | no | no |
| A text may go into the field | yes | yes | no | yes |
| A dictation ends after silence | no | no | no | 30 s |
| How much of one sound is written down | 10 min | all | 10 min | all |

The slide stays in the gesture policy for a host that turns it on
(`slides: true`). On the desktop a dictation is sent or thrown away; one whose
recogniser fails stands still with its text. iOS's reference sends after 2.5 s
whatever came; the session waits there as everywhere.

## Built as: the languages of the keyboards

Live speech starts in the likeliest language, and the keyboard in use says which
that is. `KeyboardLanguages` is a seam of `mpx_core` outside `speech/`, and nothing
in it speaks of recognition: a search for emoji and a spelling check need the same.

| Concern | Decision |
| --- | --- |
| Shape | A `ValueListenable<List<Locale>>` with `dispose`: read at once at the start of a recording, and told when it changes |
| Place | `mpx_core`, which has a native side on Android and Apple's systems. A package of its own would be a plugin for one list. `mpx_speech` would make a spelling check depend on an engine |
| Value | `Locale`, which knows retired codes (`iw`, `in`). Regions stay apart: a spelling check needs them. One per language is the speech side's rule |
| First | The keyboard in use. While that has no language (emoji, dictation), or is not told (a phone with no field open), the one before |
| Parsing | Pure Dart (`KeyboardReport`). The native sides hand over tags as the system gives them |

| Platform | Read from | Told by |
| --- | --- | --- |
| Android | The keyboard app in use: its current language and those turned on in it. Asked for without a name, which needs no package visibility; other keyboard apps are not asked about | The three settings of input methods, watched and not read |
| iOS | `activeInputModes`; the one in use from the field that has the focus | The input mode's notification, and the keyboard coming up |
| macOS | The input sources that can be selected, each by its first language | The two notifications of input sources |
| Windows | The layouts of `user32`, over `dart:ffi`; in use is that of the thread of the app's window | Each key, since Windows tells the focused window only |
| web | The browser's languages. They are not keyboards' | The browser's `languagechange` |
| Linux | Nothing. Layouts name no language, and each desktop keeps its list elsewhere | |

All are read again when the app comes to the front. iOS asks for a reason to read
the list: the package's privacy manifest gives `54BD.1`, by which neither the list
nor what is made from it may leave the device. A recogniser on a server may
therefore not be given a language that came from here alone.

## Built as: the package

### Models

| Part | What it is |
| --- | --- |
| `SpeechModelSource` | A list, and the bytes of a file from an offset. `RepositoryModelSource` has the pinned list (`PinnedSpeechModels`, made by `tool/pin_models.dart`) and a public repository |
| `SpeechModelStorage` | A directory, or a cache of the browser. A file lands when its hash is right, unpacked, its record after it |
| `SpeechModelStore` | The core's `SpeechModels`, and `deliver` for a recogniser: the files of one model, or of the identifier alone |
| `SpeechModelCatalogue` | Which models are offered and which serves a language: 1000 for each step of quality, 10 for each other candidate, 1 when it is here |
| `SpeechFetchPolicy` | What is fetched without being asked for, by network and power saving, and how a transfer holds out. The store reads no system; the host tells the conditions |

- **Neither the bytes cache nor the transfer jobs keep the files.** The cache
  evicts by age and size, checks no hash, and has no ranges on the web. A model
  stays until a person deletes it.
- **A model is ready with the voice detector.** The identifier is fetched
  before it and may fail; the paragraph model comes after it, silently.
- **A file that is broken is not fetched twice** until the next start or until
  everything is deleted, not even when a person asks: a source that is wrong
  would spend their traffic again and again.
- **Missing files come on any network by default, updates on an unmetered one.**
  The identifier's updates come on any: an old one does not know new languages.
- **The last model takes the helpers with it** when it is deleted.
- **On the web** the packed file is kept in pieces of 1 MiB, so a page that is
  closed loses less than that. Two tabs share a download by a lock.

### Language

`SpeechRouter` is a value over the catalogue, the candidates and what was
chosen; `LanguageWatch` follows one live speech. Neither hears anything.

- A language without a keyboard is refused when its model is here for another
  candidate that is not English.
- One chosen language turns the identifier off. Of several, it tells which:
  a run has one language.
- A clip is not limited to candidates or chosen languages: anybody speaks in it.
- An unsure clip fetches nothing (`fetchesForUnsure`).

### Sound

A file: the mean of the channels and of each three samples. Live: a windowed
sinc of 63 taps cut at 7.2 kHz, every third sample made, 16-bit integers out.
Other rates are interpolated, after a mean of three where at least two samples
become one. Blocks may be cut anywhere.

## Consequences

- A server and the device stand behind one seam.
- The record session's contract changed; its fakes and suites changed with it.
  How to move is in the changelogs of `mpx_core` and `mpx_capture`.
- A control has to show a wait that can be long, with a way to end it.
- A download tells the models' host the user's address.
- Turning the live text off while a voice is being recorded does not stop that
  one; the setting is read at the start.
