# ADR 0018: Cues and haptics

A small package over `mpx_core` (`mpx_cues`) plays short
samples and haptics. The **sample player** uses each platform's own
lightweight path, loads a sample from an asset or a file, has no playback
rate, and never touches the session, focus or a route: every sample is a
passing claim with the sound arbiter, which answers go on, go on at a level,
or drop. Haptics are a closed set of eleven kinds. The player and the haptic
player take no switches; a host gates them.

**Status**: Proposed (2026-12-26; decided with the maintainer in the audio
map, 2026-12-25; built: the seams, see [Built as](#built-as-the-seams), and
[Windows, Linux and the web](#built-as-windows-linux-and-the-web), not heard on
Windows or Linux, [iOS and macOS](#built-as-ios-and-macos) and
[Android](#built-as-android), run on a phone at volume 0; nothing is heard or
judged by feel)
**Relates to**: 0001 (amended: the package and its reason), 0015 (the
passing claim, the resting state, recovery)

## Context

A host's interface sounds (a sent tick, a step cue, a tone preview, an
in-app notification sound) and its haptics need a player that starts in
milliseconds and does not disturb whatever else sounds. A design for such a
player existed in a sibling effort with its own rules for the iOS session;
with one owner of the session (ADR 0015) those rules move to the arbiter.
The reference clients play short sounds differently on every platform: over
anything on a system stream on Android, as system sounds outside the session
on iOS, through the shared output device with a duck on the desktop, on a
throwaway element on the web.

## Decision

### The sample player

| Platform | Plays with | Notes |
| --- | --- | --- |
| Android | `SoundPool`, sonification usage, no focus | Voices sized for a host's samples; a longer file (a notification tone) on a prepared player |
| iOS, macOS | Prepared `AVAudioPlayer`s | Never sets the category; the arbiter's resting state is what lets them sound |
| Windows, Linux | The arbiter's output layer in `mpx_core`, mixed | No second device |
| Web | Decoded buffers on one `AudioContext` | Resumed on the first gesture |

| Area | Decision |
| --- | --- |
| Source | An asset or a file |
| Rate | None |
| Threading | One background queue |
| Failure | Never reaches the screen |
| Not loaded yet | The sample is silent; the haptic that goes with it still plays |
| Recovery | After a media-services reset the arbiter tells the player |

### Under the arbiter

- A short sound is a **passing claim** (ADR 0015). The arbiter answers from
  its table: over anything on Android, outside the session on iOS, ducking
  playback on the desktop (V-46).
- An in-app notification sound plays through the same player as a sample
  from a file, under its own claim kind.
- The ringer and quiet-mode defaults stay the player's. A sample may be
  marked "the user asked to hear it" (a tone preview) to ignore them.
- Haptics file no claim. The one rule is the platform's own: no vibration
  while the microphone records on iOS, by the arbiter's flag.

### Haptic kinds

A closed set of eleven: selection, light, medium, success, warning, error,
notification, heavy, soft, rigid, long press.

| Platform | How |
| --- | --- |
| iOS | The system's generators for each kind |
| Android | Three tiers per kind; the four kinds added to the earlier seven (heavy, soft, rigid, long press) get rows in the same tiers, with the Android reference's figures where it has them |

All figures are provisional until felt on a phone.

### Switches

None in the package. A host gates its own sink ("Sounds", "Haptics", a
per-surface sound setting).

### What a host's cue layer binds to

A host's cue vocabulary (named moments, a moment-to-sound table, its
switches and throttles) stays the host's. It binds its sink to the sample
player and the haptic player, registering a file or an asset per sound.
`mpx_ui` gets a hook of the same kind for its six direct haptic calls, so a
host points mpx's own UI at the same layer: `MpxHapticsScope`, over four
moments (a swipe selects, an item is refused, lifted, dropped). The default
plays the system's haptics as before.

### Built as: the seams

The package's name is `mpx_cues`. Its dependencies are Flutter and `mpx_core`.

| Part | Is |
| --- | --- |
| `SamplePlayer`, `SamplePlayback` | The seam a host sees: load, play, unload; a play tells how it ended (finished, stopped, silent) and can be stopped, for a tone preview that has to end with its row |
| `PolicySamplePlayer` | The player over the arbiter, a `SamplePolicy` and `SampleHands`; the host creates one per app |
| `SamplePolicy` | How many samples sound at once, and what the ringer and the quiet mode silence |
| `SampleHands` | The platform side: open a source, make it sound, tell the ringer |
| `HapticPlayer`, `HapticKind` | Play and prepare one of the eleven kinds |
| `HapticPattern`, `HapticSegment` | A vibration of its own; see [Patterns](#built-as-patterns) |

- **One player in Dart over a narrow platform side**, as the arbiter is over
  its hands. The claim, the ringer rule, the retry and the recovery are one
  code with one test; a platform side opens samples and plays them.
- **What a play is for** is one value of the play, not of the sample
  (`SampleUse`): feedback, the sound of a notice, or asked for. The same tone
  is a notice's sound and, in a picker, asked for. A notice files the in-app
  notification sound's claim, the other two a short sound's.
- **The ringer is read without waiting.** The platform side keeps the value up
  to date, so a play has no round trip before it.
- **A sample that is not loaded files no claim**: it would duck the desktop's
  music for a silence. Its play starts the load, which is also the retry
  after a failed one.
- **An arbiter that says wait means silence**: a late tick is worse than none.
- **Recovery** is `SoundArbiter.addResetListener`: every loaded sample is
  opened anew.

| Default | Android | iOS | Desktop | Web | Row |
| --- | --- | --- | --- | --- | --- |
| Samples at once | 4 | any | any | 1, the newest | V-46, S-10 |
| Silent with the ringer on | vibrate, silent | the system's own switch | none | none | below |
| Silent in the quiet mode | yes | no | no | no | below |

The Android ringer default is the cue-only design's, which the map kept (only
the normal ringer sounds, and Do Not Disturb silences). The reference's ticks
check for silent alone (S-04); a host that wants that gives a `SamplePolicy`
with `silentRingers: {RingerMode.silent}`. The voice count is settled under
[Android](#built-as-android).

### Built as: Windows, Linux and the web

These have no pool of samples to lean on. `DecodedSampleHands` reads the files,
one after another, and keeps them decoded; a `SampleOutput` decodes a file and
plays what came of it. Two are there, and a host may bring its own.

| | Windows, Linux (`SampleOutput.mixed`) | Web (`SampleOutput.inBrowser`) |
| --- | --- | --- |
| Plays with | The arbiter's `SoundDeviceLayer`, handed over by the host | One `AudioContext`, a gain per voice |
| Reads | WAV, MP3, FLAC; Ogg/Opus where the host gives an `OggOpusCodec` | What the browser reads |
| A file is | A path | A URL the page may read, as a `blob:` one |
| Limits | 10 MB a file (V-46's row S-10); 10 minutes decoded, as a small file may be a long silence | 10 MB a file |
| Haptics | None: `NoHapticPlayer` | Patterns only; see [Patterns](#built-as-patterns) |

- **The layer stays its owner's.** The samples never open, choose or close a
  device; disposing them leaves it open for what else sounds.
- **Decoding is the layer's** (`SoundDeviceLayer.decode`): the library that is
  there already reads the three formats, so no second one is vendored.
- **The web's context is made at the first touch**, not before: Chrome writes a
  warning for one made in an untouched page. The files are decoded without it
  (an `OfflineAudioContext`), so they are ready by then.
- **In an untouched page the output refuses by itself.** A passing claim never
  reaches the arbiter's hands, so their refusal does not cover it. What counts is
  `navigator.userActivation`; a host that knows better answers with `mayStart`.
- **A play while the context wakes** waits up to 300 ms (inferred: the first
  click's own tick should be heard, a later one should not) and is silent beyond.
- **A context the browser stops** (a call, on a phone) ends every voice, since
  none would end by itself, and the next touch wakes it.

What was run, 2026-12-26:

| | Run | Heard |
| --- | --- | --- |
| macOS arm64, the desktop's path | Contract suites over silent devices, native decoder included; one output with music and samples, over the fake layer | not heard |
| Linux, Windows | Not built and not run here; the `check` job (Linux) and `cues-windows` run the same suites | **not heard** |
| Chrome, headless | Contract suites (autoplay allowed by a flag); without the flag, a real click: silent before it with an empty console, played inside it and after | not heard |
| Safari, Firefox | Not run | not heard |

### Built as: iOS and macOS

`SampleOutput.prepared` behind the same `DecodedSampleHands` as the desktop and
the web: Dart reads the file and hands the bytes over once, a sample is the
number it is open by, and a play is a call answered when it is over. The
interface got `release`, as a sample now holds something outside of Dart.

- **A player per voice.** One `AVAudioPlayer` waits ahead for each open sample;
  one whose voice is over is used again, four kept at most. All of it on one
  queue.
- **The session is never set.** The system turns it on, as it stands, for a
  player that plays *or gets ready*. So a player is made ready only while the
  session mixes; in any other a sample loaded at start would silence another
  app's music. It then starts unprepared.
- **Before the arbiter turns the session off** every voice stops: the samples are
  one entry of `MpxSoundOutputs`. A sample caught by the rest is cut, and the
  next one sounds at rest.
- **An interruption and a lost sound service end every voice**; none would end by
  itself. The players of before are dropped with the service, and the arbiter's
  reset has every sample opened anew.
- **Where a host has a device layer on macOS**, that comes first.

| Kind | The system's generator |
| --- | --- |
| selection | selection |
| light, medium, heavy, soft, rigid | the impact of that name |
| long press | medium impact |
| success, warning, error | the notification of that name |
| notification | none exists: a soft impact, then a light one 80 ms later, each at 0.6 (own figure, not felt) |

`AppleHapticPlayer(figureOf:)` replaces any of them. macOS has no haptics here,
as the desktop reference.

**No haptic while the microphone records.** The rule of the design holds, as a
value of `HapticPolicy` (on for iOS only) that `PolicyHapticPlayer` reads against
`SoundArbiter.microphoneRecords`. The system says the same: it lets no haptic
through while a session takes input unless
`allowHapticsAndSystemSoundsDuringRecording` is set; it is off by default, the
arbiter's hand does not set it, and it read back off under a recording's claim.
What follows for the feature table's iOS rows:

| Row | Moment | Felt |
| --- | --- | --- |
| S-11 | light as the recorder starts | No, if fired once the claim is granted |
| S-12 | selection on send, error when too short | Yes, once the recording's claim is given up |

Turning the value off is not enough for S-11: the session has to allow it, and
`AppleSoundSetup` has no field for that yet. By the documentation and the value
read back, not by hand: that is the device checklist's.

What was run, 2026-12-26, at volume 0, so **not heard**:

| | Run | Latency, call to first frame: median, p95, worst (40 plays) |
| --- | --- | --- |
| macOS 26.6.1 | Contract suites, two at once | at rest 33.0, 40.5, 44.2 ms; beside a claim for music 34.0, 41.3, 44.7 |
| iPhone 17 Pro Max simulator, iOS 26.4 | The same, and in the real session: rest, a made-up reset and interruption | at rest 30.0, 34.5, 35.1 ms; beside a claim for music 34.1, 42.8, 43.5 |

Debug builds. The first frame is reckoned from the player's own position and the
output's latency. Beside music means a claim alone, with nothing playing.

**Not checked on a real iPhone**: any haptic (the simulator has no engine), the
silent switch, another app's music beside a sample, a real reset or interruption.
**Open on the simulator**: a recording's claim after a sample. That day turning
play and record on never came back once anything had sounded, a bare
`AVAudioEngine` included: the Mac did not answer for its microphone. The checks
are in the example's `recording_test.dart`.

### Built as: Android

`SampleOutput.pooled` behind the same `DecodedSampleHands`, over the same channel
as iOS and macOS. Dart reads the file and hands the bytes over once.

| A sample | Plays on |
| --- | --- |
| Up to 1 MB decoded, played as the pool's usage | A stream of the system's `SoundPool`, which holds it decoded |
| Longer, or one the pool cannot decode | A prepared `MediaPlayer`, from memory; one waits ahead |
| Any, played as another usage | A `MediaPlayer` made at the play and kept for the next |

- **What a play is for reaches the platform.** `SampleHands.play` and
  `SampleOutput.play` got the `SampleUse`: on Android each has a volume and a
  ringer rule of the system's own, and a pool plays as one usage only.
- **The end of a pooled sample is reckoned**, from the file's length: the pool
  does not tell it. It gives a stream back when a new one needs it, and tells
  nobody either, so the oldest voice is ended by us first.
- **1 MB is the pool's own limit**: it cuts what is longer without a word.
- **No focus, no route, no session**, and no call to the arbiter's hand: a sample
  is a passing claim, and the table is what silences it while something records.
- **The ringer is a seam**, `DeviceRinger`, so that another output for Android
  keeps it. Any filter of interruptions counts as the quiet mode.

| Use | Usage | Why |
| --- | --- | --- |
| Feedback | assistance sonification | The design's; the reference's ticks are on the system stream (S-10) |
| Notice | notification | The reference's channels |
| Asked for | alarm | The reference's preview (N-12). On the system's stream a silent ringer would silence what the user asked to hear |

All three, the streams and the limit are `AndroidSampleSetup`.

**Voices: 4, settled.** The reference has 3, for two ticks 100 ms apart, which it
never fills. A host's quickest step is 40 ms with ticks of 90 ms, so three of them
overlap, and a fourth voice keeps them from cutting a tone that still rings. The
pool has a fifth stream for a voice that fades out.

**Haptics.** The best tier wins that the device has and the figure describes.

| Kind | Primitives (Android 11) | Effect (10) | Waveform, ms at strength of 255 (8, with amplitude control) | Pulse, ms |
| --- | --- | --- | --- | --- |
| selection | tick 0.5 | tick | 1 at 65 | none |
| light | click 0.35 | click | 7 at 65 | none |
| medium | click 0.7 | click | 7 at 145 | 70 |
| heavy | click 1 | heavy click | 7 at 255 | 80 |
| soft | low tick 0.7 (12) | tick | 10 at 175 | 55 |
| rigid | tick 0.9 | click | 3 at 225 | 50 |
| success | click 0.7, after 65 ms 1 | double click | 14 at 175, 65 off, 14 at 255 | 65 |
| warning | click 0.9, after 65 ms 0.7 | double click | 14 at 225, 64 off, 14 at 175 | 65 |
| error | click 0.8, 0.8, 1, 0.55, 50 ms between | heavy click | 14 at 200, 48 off, 14 at 200, 48 off, 14 at 255, 48 off, 20 at 145 | 65 |
| notification | quick rise 0.6, after 30 ms click 0.6 | click | 20 at 145 | 50 |
| long press | click 0.8 | heavy click | 20 at 200 | 70 |

The waveforms are the reference's, but for the notification and the long press,
which it has no figure for. Its pulses give the last column where they are one;
of a pattern we play one. The two better tiers are ours, shaped after them. All
provisional until felt.

- **Touch feedback off is off.** The system holds a vibration marked as touch to
  the user's switch from Android 13 on; before it we read the switch. The
  reference's recorder haptics (S-11 to S-13, S-16) go past the switch; the
  design's rule is kept here instead.
- `AndroidHapticPlayer(figureOf:, highest:)` replaces figures and keeps to a
  lower tier, to feel each on one phone.
- A recording does not still a haptic (S-11 to S-13): `HapticPolicies.android`.

What was run, 2026-12-26: contract suites over a made-up native side, the native
logic on the JVM over a made-up pool, players and motor, and a debug build of the
example. `example/integration_test/android_cues_test.dart` then ran on a Samsung
SM-S938B (Android 16) at volume 0: the contracts on the real system, each haptic
tier, a sample beside a recording and a call, and the usage and stream of each
use as the system lists them (sonification on the system volume, notification on
its own, alarm on its own). The ringer and Do Not Disturb are read as the system
has them (it rang and was not quiet). The calls for haptics were accepted; **nobody judged
how they feel, and nothing was heard**. Not checked: the ringer modes, Do Not
Disturb, and what `--dart-define=ALOUD=true` adds: the latency, two plays 60 ms
apart and a long sample, heard by the phone's own microphone.

### Built as: patterns

A notice may have a vibration of its own (N-07: two short, one long, or the
web's), which no kind says. `HapticPlayer.playPattern` takes a `HapticPattern`:
segments on or still, each with a length, a strength where one is wanted, and the
kind `nearest` to the whole. It is played once; a new haptic ends it on Android
and the web.

| | `patternSupport` | Made of | Not possible |
| --- | --- | --- | --- |
| Android | `timed` | A waveform. No strength given is the device's usual one | Strengths before Android 8, or on a motor without them: on or still, and the caller is not told which |
| iOS | `nearest` | The figure of the nearest kind | A length: the generators make touches |
| Web | `timed` | The page's vibration, where the browser has it | Strengths; anything before the first touch of the page; knowing whether the device has a motor. Safari has none: `NoHapticPlayer` |
| macOS, Windows, Linux | `none` | Nothing | |

- **The same switch as the kinds.** On Android a pattern is touch feedback like
  them: nothing with touch feedback off or without a motor, and the ringer is not
  read. `HapticPolicy` stills both alike.
- **The nearest kind is the pattern's, not the caller's branch.** A caller plays
  one thing everywhere. `patternSupport` is for a setting that wants to offer
  patterns only where they are felt.
- **iOS would need another engine** (Core Haptics) for a length. It is not built:
  it has a life of its own to look after (it stops with the app's audio and has
  to be started again), and whether it obeys the user's haptics setting as the
  generators do is an open question here, with no iPhone to answer it. A host that
  wants the rhythm gives touches by `AppleHapticPlayer(patternFigureOf:)`.
- **The web's kinds stay silent**: its references vibrate for a notice only, and a
  browser's shortest buzz is no touch. `WebHapticPlayer.open(lengthsOf:)` gives
  them lengths.
- **Checked** by the contract on every hand, on the JVM over a made-up motor, and
  in Chrome over a made-up vibration. On the Android phone above the contract
  ran on every tier and its calls were accepted. **Nobody has felt one.** `HAPTICS_BY_HAND` in the example plays them all
  for a hand.

## Why

- A package of its own keeps the vibrate permission and the players' native
  code out of a host that only shows video, and lets a host take cues with
  `mpx_core` alone: no Media3, no camera, no codec.
- A passing claim lets one table decide what a tick does to playback on each
  platform, and keeps the player from ever owning the session.
- A closed haptic set makes the Android tiers a table that can be felt and
  fixed once.

## Rejected

The tickets record no rejected alternative. Three session rules of the
earlier cue-only design are replaced: the arbiter owns the session
(category, activation, the return to rest). Two hold: a cue never
deactivates the session, and session calls stay off the main thread.

## Consequences

- A host that wants only cues takes `mpx_core` and `mpx_cues`.
- The vibrate permission comes with this package, which declares it.
- Samples are the host's. No mpx package carries audio assets.
- Contract suites: the sample player and the haptic player on each platform.
- A sibling effort's build tickets for a sample player, haptic kinds and a
  haptics sink are replaced by a pointer to this design. Its vocabulary of
  seven haptic kinds is a subset and does not change; its spec is amended in
  four places: its session rules 1 to 3 (the arbiter owns them), the "own
  video" and "recording" rows of its silence table (the arbiter's verdicts),
  the haptic kinds (a subset of eleven), the device pass rows about the
  player (they move here).

## Unverified

On an Android phone the latency from the Dart call to a sound that is heard, with
the arbiter asked first, and every haptic figure are still to be measured or felt (the arbiter
milestone's first issue and this milestone's device checklist). Windows and
Linux are accepted by contract suites and marked "not heard" until a
machine exists.

## Open in implementation

- The Android haptic figures, by hand.
- On the desktop a sample played before anything held the sound goes to the
  system's default output, not to the one the user chose: the choice reaches the
  layer with a holder's decision, and a passing claim makes none. The arbiter or
  its desktop hand has to tell the layer; the samples may not choose a device.
- Whether a host may have haptics while it records on iOS: `AppleSoundSetup`
  would need to carry the session's own switch for it.
- `mpx_editor` makes haptic calls of its own beside `mpx_ui`'s six (the crop
  wheel, the colour and the cutout panels). Only `mpx_ui`'s hook was decided;
  whether the editor takes the same one is not.

## Provenance

Audio map (chat_scroll_view `.scratch/audio/`): decisions `08` (the passing
claim, the session rules), `09` (the package), `13` (cues and haptics), `21`
(the notification sound's claim), `23` (contracts); the feature table
`table.md` (rows S, V-45 to V-47); research `05-own-inventory.md` section 5
(the verdicts on the earlier design).

## Related

ADR 0001 (topology), 0015 (the sound arbiter).
