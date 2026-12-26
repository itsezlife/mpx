# ADR 0018: Cues and haptics

A small package over `mpx_core` (`mpx_cues`, a working name) plays short
samples and haptics. The **sample player** uses each platform's own
lightweight path, loads a sample from an asset or a file, has no playback
rate, and never touches the session, focus or a route: every sample is a
passing claim with the sound arbiter, which answers go on, go on at a level,
or drop. Haptics are a closed set of eleven kinds. The player and the haptic
player take no switches; a host gates them.

**Status**: Proposed (2026-12-26; decided with the maintainer in the audio
map, 2026-12-25; nothing is built, measured or felt; `mpx_cues` is a working
name)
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

Nothing was built. Latency from the Dart call to sound with the arbiter
asked first, which Android volume slider moves a short sound, and every
haptic figure are to be measured or felt on devices (the arbiter
milestone's first issue and this milestone's device checklist). Windows and
Linux are accepted by contract suites and marked "not heard" until a
machine exists.

## Open in implementation

- The Android tier figures for the four added kinds.
- The voice count of the pool.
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
