# ADR 0018: Cues and haptics

A small package over `mpx_core` (`mpx_cues`) plays short
samples and haptics. The **sample player** uses each platform's own
lightweight path, loads a sample from an asset or a file, has no playback
rate, and never touches the session, focus or a route: every sample is a
passing claim with the sound arbiter, which answers go on, go on at a level,
or drop. Haptics are a closed set of eleven kinds. The player and the haptic
player take no switches; a host gates them.

**Status**: Proposed (2026-12-26; decided with the maintainer in the audio
map, 2026-12-25; the seams are built, see [Built as](#built-as-the-seams);
no platform side is, and nothing is measured or felt)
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
| Samples at once | 3 | any | any | 1, the newest | V-46, S-10 |
| Silent with the ringer on | vibrate, silent | the system's own switch | none | none | below |
| Silent in the quiet mode | yes | no | no | no | below |

The Android ringer default is the cue-only design's, which the map kept (only
the normal ringer sounds, and Do Not Disturb silences). The reference's ticks
check for silent alone (S-04); a host that wants that gives a `SamplePolicy`
with `silentRingers: {RingerMode.silent}`. The voice count is the reference's
until the Android side settles it.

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
- The vibrate permission comes with this package; the host declares it.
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

No platform side was built. Latency from the Dart call to sound with the arbiter
asked first, which Android volume slider moves a short sound, and every
haptic figure are to be measured or felt on devices (the arbiter
milestone's first issue and this milestone's device checklist). Windows and
Linux are accepted by contract suites and marked "not heard" until a
machine exists.

## Open in implementation

- The Android tier figures for the four added kinds.
- The voice count of the pool (3, the reference's, for now).
- No vibration while the microphone records on iOS: the haptic player's iOS
  side settles whether the rule is needed.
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
