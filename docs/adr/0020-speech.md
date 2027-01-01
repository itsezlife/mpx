# ADR 0020: Recognition on the device

Speech becomes text behind seams of `mpx_core`: a recogniser of finished
recordings, one of live sound, a control of the models on the device, and the
sound of a clip as samples. `mpx_speech` implements them over an on-device
engine. A service implements the same seams without it.

**Status**: Proposed (2027-01-01; built: the seams, their fakes and contracts,
the record session over the live one and the sound of a clip, see
[Built as](#built-as-the-seams); the models, the language rules and the
resamplers, see [Built as: the package](#built-as-the-package); the engine's
owner, see [Built as: the engine](#built-as-the-engine); the recogniser of
recordings, see [Built as: recordings](#built-as-recordings); that of live speech,
see [Built as: live speech](#built-as-live-speech); the whole for a host, see
[Built as: one value for a host](#built-as-one-value-for-a-host))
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
| Sound | Made 16 kHz mono; a recording's off the main isolate, live sound on it, where it costs a thousandth of the time. A round's sound comes from the system's decoder in `mpx_player`; Linux has none |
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
- **What a recogniser needs is fetched side by side**: the detector, the identifier
  and the model. One after another, the wait for each answer doubled the time of a
  first download (21.5 s against 9.6 s for 39 MB on the same line). Without the
  detector or the model the rest is stopped; the identifier may fail. The
  paragraphs come behind, and nobody waits for them.
- **A file that is broken is not fetched twice** until the next start or until
  everything is deleted, not even when a person asks: a source that is wrong
  would spend their traffic again and again.
- **What comes by itself is the platform's** (below), and the host narrows it to
  the networks a person let media come on by themselves (`onlyOn`).
  The identifier's updates come on any network that is left: an old one does not
  know new languages.
- **The rules hold for as long as a transfer lasts.** One that nobody asked for is
  measured against them with each piece and before it is tried again; where they
  turned against it, it stops with what it has, and goes on at the next use that
  they let. Without a network it holds out as any other. One that a person asked
  for goes on everywhere.
- **A pause is a person's word** and is kept with their choices: after a restart
  too, only asking for that model ends it.
- **The last model takes the helpers with it** when it is deleted.
- **On the web** the packed file is kept in pieces of 1 MiB, so a page that is
  closed loses less than that. Two tabs share a download by a lock.

| By itself comes | Android | iOS | desktop | web |
| --- | --- | --- | --- | --- |
| A missing file | not when roaming | on any network | on any network | on an unmetered one |
| A newer revision | on an unmetered network | on an unmetered network | on any network | on an unmetered one |
| A newer identifier | on any network | on any network | on any network | on an unmetered one |
| Asking for a recording's text asks for its model | no | yes | no | yes |

The last row is `ClipHearingPolicy`'s (`asksForModel`). Where it says no and the
rules are against the download, the recording ends with `noModel`, and the host
leads to the models. Nothing comes by itself while the device saves power.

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

## Built as: the engine

`SpeechEngine` owns the one recogniser of `tinyasr`. Who wants something heard
takes a turn, asks it for a language or a run, and ends it. Loading is no call of
its own: a turn names the files it needs, and waits for them.

| State | Somebody asks for a live turn | A clip asks | The system warns of memory | It breaks down |
| --- | --- | --- | --- | --- |
| Nothing runs | Begins | Begins; waits while the device is hot | Everything is unloaded | |
| A clip is heard | Begins; the clip's turn is over (`gaveWay`) | Waits for its turn | The turn is over (`memory`), everything is unloaded, the next clip goes on | The turn is over (`crashed`) |
| Live speech | Begins. With the same recogniser both are heard; with another it waits until the first is over | Waits | It goes on; everything is unloaded after it | Every turn is over (`crashed`) |

- **A turn is over, never paused.** The recogniser of clips begins its clip anew
  with the next turn, so a clip that gave way is first again without a queue that
  knows it.
- **Models that are waited for are claimed in order.** Live speech that changes
  its recogniser gives the old one up first, so that two cannot wait for each
  other.
- **Unloading closes the whole engine**, a minute after the last turn. In a page
  nothing else gives memory back, and there is one path for idle time, a warning
  and a breakdown. The start of an isolate is small beside a load.
- **No engine and one that did not open are two answers** (`mayOpenLater`). Without
  a library, or a browser that can run it, nothing is tried again. An isolate that
  did not start or a module that was not fetched is tried again at the next use,
  but not within 3 s (`opensAgainAfter`): who asks meanwhile fails at once.
- **A file that is refused** is discarded by the engine, which knows which of them
  it was. A paragraph model or an identifier is done without.
- **Shares, not a verdict.** The client tells the share of every language
  (`sharesOf`), since an unsure clip goes to the likeliest language with a model
  here. What is speech is measured before, by energy.
- **Heat and memory warnings are two listenables of the host**, as in the asset
  cache. `mpx` reads the thermal state; no package reads memory warnings, which
  Flutter's binding tells (`didHaveMemoryPressure`).

### By platform: `SpeechEnginePolicy`

| | Android | iOS | desktop | web |
| --- | --- | --- | --- | --- |
| Threads, at most 4 | cores from 90 % of the fastest, from 60 % beside a single fastest | cores for speed | cores for speed | the browser's number; 1 in a page that is not isolated |
| Held to those cores | yes | no | no | no |
| Beam, live and clip | 4, 4 | 4, 4 | 4, 4 | 1, 2 |
| On a small device | 2, 2, low effort | 2, 2, low effort | 2, 2 | 4, 1, low effort |
| A small device | no dot products | no dot products | under 4 cores, or no dot products | one thread |

On all of them: unloaded after 60 s and on a warning, clips wait for heat, 20
minutes at most for a clip, 256 characters of each text around it, one more try
after a breakdown. Windows and Linux on x86 do not say which cores are for speed:
all count there, and on Windows half of the threads are taken for cores. The
client's web reference changes the beam of files by how fast the last one went;
that is not carried over.

## Built as: recordings

`DeviceClipRecogniser` is the core's `ClipRecogniser` over the engine, the store
and the router.

| Step | What happens | What can end it |
| --- | --- | --- |
| Asked | A request for the same recording in the same language joins the one there is | Unavailable, sound not supported, too long: at once, without a turn in the queue |
| Its turn | The file is lent | Unreachable, also after 120 s; a file that comes later is given back |
| The language | An asked one goes first. Otherwise the identifier is fetched (30 s at most), the first 90 s are read, and the speech in them, at most 30 s, is identified | Language unknown, language not supported |
| The model | Fetched if the policy lets it. The engine's turn is given back meanwhile | No model, with or without a failed fetch |
| Heard | 0.25 s of silence, what was read, then the rest in pieces of 4 s. The text is told every 0.5 s at most | Too long, no speech, failed |

- **Interrupted, it stays at the head of the queue** and begins anew with its next
  turn. The language is not asked for again, and the file is not lent again.
- **Nobody listens, nobody hears.** The last listener that leaves stops the work.
- **Off the main isolate**: the codec and `ClipSounds` decode off it already. Each
  piece is then made 16 kHz and measured in a short isolate of its own
  (`compute`), which hands its result over without a copy. A worker that stays
  would save its start, a fraction of a millisecond for 4 s of sound, and need an
  owner. In a page a piece is made between two others.
- **A whole file is in memory only compressed**, since the codec takes it so. Its
  samples never are: at most the first 90 s, at 16 kHz.
- **How much is speech** is `SpeechMeter`'s: frames of 30 ms, 12 dB above the
  quietest tenth and above -55 dBFS, with seven frames around each. It takes the
  samples of a file and the integers of live sound.
- **A warning of memory is a failure** of the recording that is heard: the seam
  has no state for it, and beginning anew would load the model again at once.
- **A model that does not load** is discarded and asked for once more. Where its
  file was only gone it comes again; otherwise there is no model.
- The writer's name is the model's id and the first eight digits of its hash.

**Open: a narrow beam loses short voices.** With a beam of 2 the library writes
nothing for one of the three synthetic voices, a single word of half a second,
with 200, 250 or 400 ms of silence before it, and writes it with 100, 300 or 500.
With a beam of 4 it always does. Two is the beam of clips on small devices and in
isolated pages; it has to be tried with real short voices before it stays.

Not carried over from the references: a second look at the language with the whole
recording, and ending the engine when a page is hidden.

On an M-series Mac with four threads, 12 minutes of synthetic speech took 11.5 s,
63 times as fast as it was said, the first text after 0.7 s, and the isolate that
asked waited 14 ms at most (JIT). A phone was not measured; the bench is
`packages/mpx_speech/example`.

## Built as: live speech

`DeviceRecordRecogniser` is the core's `RecordRecogniser` over the same three. Each
`listen` has its own sound, its own watch over the language and, for each language
it writes in, a writer with its own turn of the engine.

| State | Sound comes | A pause | Another language is sure, or picked | The end |
| --- | --- | --- | --- | --- |
| `kept` | Kept. A model that is here is loaded ahead | The sound is broken there | A pick is remembered; nothing is fetched | Done, without a text |
| `loading`, `downloading` | Kept | The same | The other model is waited for instead | Waited for; silence alone is done |
| `needsModel` | Kept, and the identifier hears it | The same | Fetched, if it was heard or picked | `noModel` |
| `listening` | Written, at most 1 s ahead of what the engine heard | The run is finished, every word committed, and the turn given back | The old writer goes on until the files are here; then a new one hears everything | The run is finished, then done |

**Two languages in one recording.** The references judge all the speech since the
start, and hear everything again in the language they are then sure of. Two things
differ here, both after replays of Russian and English with the real models:

- Once a language is known, the identifier is given the last 5 s only, in pauses and
  after every 5 s of speech. With all of it, 18 s of Russian after 4 s of English were
  never told.
- English that follows another language of the same model changes nothing. In Russian
  the model writes English sentences as they are; in English it turned the Russian ones
  into nonsense, and dropped clauses when it committed them. The other way round
  everything is heard again in Russian, which writes both.

A phrase is still lost now and then where the languages meet. Two languages of two
models are as in the references: what was said in the first is heard again in the
second.

A pick is kept as the one chosen language, and the choice of none as none
(`keepsPicked`), as on Android.

A language that a person picks, or chooses alone in the settings while a text is
written, replaces what was heard. Where its model has to be fetched, the words of
the other language are not shown from then on, only the download: a text that goes on
in a language the person just left reads as if the pick had been ignored. The old
writer stays behind it, and its words come back when the model does not arrive. A
change in the settings that leaves the language of the text among the chosen ones
starts nothing anew.

- **The sound is kept as 16-bit integers at 16 kHz**, 1.9 MB a minute. What was
  written goes after ten minutes: another language then begins behind the words
  that stay. What nobody heard yet never goes.
- **On the main isolate.** Resampling and measuring take 1.2 ms for a second of
  sound (AOT, M-series Mac), 0.02 ms a block. Recordings are read faster than they
  are said, and go elsewhere.
- **No committed word for long starts the engine anew**, `renewsAfter`. See below.
- **Words that are committed stay**, also where the paragraph model would set
  them again at the end.
- **A switch that fails** goes back to the writer before it, from where that was,
  and is not tried again until a person picks.
- **A breakdown** is tried again once for each place in the sound, from the last
  committed word.
- **The last language** is one value the host stores (`LastHeardLanguage`): it is
  read at each start and written when the identifier is sure.
- While somebody waits for the last words, a second of work without a change tells
  the same value again, so that the session does not take a long silence for a
  recogniser that hangs.

### Sound without an end

The library keeps all sound since the last word it committed, and decodes all of it
again every 0.32 s; what that takes grows by some 30 MB for each second. It commits
at the end of a sentence, at a pause, or after 20 s at a gap between two words. Many
voices at once, and speech in a language that is not the chosen one, have none of
these. A silence is kept too, which costs little.

After `renewsAfter` (12 s) without a committed word the run is given up, and a new
one begins:

| What is open | What is done |
| --- | --- |
| Words | They are committed up to the longest pause between two of them in the later half. The rest stays shown until the new run has written it. That run begins 4 s before the cut, so that it knows what was said, and its words before the cut are left out |
| Words, the last over 4 s ago | All are committed. The new run begins 1 s back |
| None | The new run begins 1 s back. A silence by `SpeechMeter` too is forgotten, and another language does not hear it again |

The run is not finished but cancelled: finishing writes the end of the sentence
anew, and words that were shown could go.

Two minutes of each sound, the process's memory footprint at most, of which some
140 MB are there before the model is loaded (JIT, M-series Mac):

| Sound | The library alone | Live | A recording |
| --- | --- | --- | --- |
| Speech | 273 MB | 277 MB | 267 MB |
| Speech without pauses | 308 MB | 333 MB | 375 MB |
| Noise | 208 MB | 220 MB | 230 MB |
| Music | 215 MB | 239 MB | 238 MB |
| Four voices at once | over 1.5 GB after 70 s | 614 MB | 416 MB |
| Another language | over 1.5 GB after 40 s | 613 MB | 321 MB |

The library has bounds of its own since `tinyasr-e415ca0`: past 20 s it drops what it
wrote no word on, takes an earlier sentence end that is sure, and waits no longer for
a slow device. Alone, 92 s of French heard by the Russian model now take 562 MB at
most, before 4.3 GB. `renewsAfter` stays: it acts earlier, and where there are words
without an end. The table is from before.

Longer it does not grow. Six minutes live of the last two took 556 and 641 MB at
most, and 340 to 500 MB most of the time; recordings of 20 minutes 822 and 756 MB at
most, the sound itself among it.

- **12 s.** Ordinary speech has a word committed within 7 s, with pauses or without,
  so nothing is cut and the text is the same. One sentence of 38 s is cut: of its
  107 words one was missing with any value from 12 to 16 s. The library wavers on
  that word without a cut as well. Cut without the 4 s before it, such a sentence
  lost or doubled up to three words.
- **The text is not the same on a busy machine**, with a limit or without: the
  library then decodes at other moments.
- **A recording needs no limit.** The library reads it in pieces of 20 s at most,
  and always gets on.
- **Words around a silence are whole**: with pauses of 4, 5, 6, 7 and 23 s and a
  renewal every 5 s, they are the same with the real model. Ten minutes of a quiet
  room grow by 36 MB without a renewal, and by 3 or 4 MB with one every 5 to 30 s.

### By platform: `LiveSpeechPolicy`

| | Android | iOS | desktop | web |
| --- | --- | --- | --- | --- |
| A model is fetched for a language that is only likely | yes | no | yes | yes |

On iOS the terms of the keyboard list forbid that anything made from it leaves the
device, and a download names the language. There a model is fetched for a language
that was chosen, picked or heard; the identifier serves every language and may come
at any time. `LiveSpeechStage.needsModel` was added to the seam for what waits. It
also says that automatic downloads are off.

With a model in memory a word is there 0.35 s after it was said (0.22 to 0.50), and
committed 2.3 s after it (JIT, M-series Mac, load average 5.7). 115 s that were kept
took 26 s to catch up. A phone was not measured.

## Built as: one value for a host

`DeviceSpeech` is the engine, the store and both recognisers in one, with every
policy in `DeviceSpeechPolicy`. Each host would have put them together the same
way, and the order is not obvious: the store offers files by the engine's version,
which is known only once the engine opened, and the engine discards into the store.

- **Everything is there when it is made**, and nothing is opened. The store asks the
  engine for its version when it first looks, and again while that fails.
- **Live speech is offered once the device is known**, also where the engine did not
  open this time. Without an engine, or a place for models, it never is.
- **When the engine opens later**, for whomever, the list of models follows.
- The parts stay public for a host that needs another order.

## Consequences

- A server and the device stand behind one seam.
- The record session's contract changed; its fakes and suites changed with it.
  How to move is in the changelogs of `mpx_core` and `mpx_capture`.
- A control has to show a wait that can be long, with a way to end it.
- A download tells the models' host the user's address.
- Turning the live text off while a voice is being recorded does not stop that
  one; the setting is read at the start.
