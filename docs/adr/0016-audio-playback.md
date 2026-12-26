# ADR 0016: Audio playback

`mpx_player` plays items without a picture. Engines sit behind the pool's one
engine seam, chosen by a resolver from the item's kind and MIME type: the
system players where they open the format, and our own **PCM path** (the
bundled Ogg/Opus codec, a speech time-stretch that keeps pitch, one small
output layer) where they do not. Above the pool one **shared player** per app
holds two slots, a voice slot (voice and round items) and a music slot, each
with its own queue. A row, a bar or a system control is a view of a slot by
item key, never its owner. A queue pulls a window from a **queue source** the
host gives and decides what is next by policy. One **now-playing publisher**
feeds the platform's system controls from the audible slot. None of it says
"message".

**Status**: Proposed (2026-12-26; decided with the maintainer in the audio
map, 2026-12-25). Provisional: nothing is built or measured, and it is final
only after the playback milestone's first issue reports the PCM path heard
(chat_scroll_view `.scratch/audio/issues/26`; see
[Exit condition and fallback](#exit-condition-and-fallback-for-the-pcm-path))
**Relates to**: 0001 (amended), 0002 (ranged reads), 0004 (amended: seam
changes, the pool as a client), 0012 (transfers), 0015 (the arbiter), 0017
(the codec seam)

## Context

Only the video player makes sound and it assumes a picture: the engine
contract demands a texture at `ready`, the source's MIME defaults to
`video/mp4`, and there is no backend for Windows, Linux or the web. Voice
messages are Ogg/Opus, which Apple's player neither opens nor writes; Media
Foundation has no Ogg container; Linux has no system player to rely on.
The reference clients play voice with speed and pitch kept, keep a queue per
kind built from the chat's history, and publish one now-playing snapshot to
the system. The desktop reference plays every sound through its own decode,
stretch and device path.

## Decision

### Engines

All behind the pool's one engine seam. The shared player and the queue never
know which one plays.

| Platform | Voice (Ogg/Opus) | Music | Round |
| --- | --- | --- | --- |
| Android | Media3 | Media3 | Media3 (as today) |
| iOS, macOS | PCM path | AVPlayer for what it opens; Ogg/Opus files on the PCM path | AVPlayer (as today) |
| Windows, Linux | PCM path | PCM path for MP3, FLAC and WAV; AAC and the rest wait for a decoder | no backend (below) |
| Web | one long-lived `<audio>` element; the codec's WASM build where the browser cannot play Ogg/Opus | the same element | one `<video>` element |

The PCM path decodes through the codec seam (ADR 0017), stretches speech
with pitch kept and writes to one small output layer; on the desktop that
layer is the arbiter's device layer (ADR 0015). It asks for no focus and no
session.

### Seam changes

| Change | Detail |
| --- | --- |
| Readiness without a picture | An audio-only item reaches `ready` with no texture and no video size. The engine contract suite splits into a core part and a picture part |
| Pitch kept | Stated in the contract for the speed range the policies use. What a platform does to pitch above 1× stays a policy value (V-28: the Android reference's 0.98 is copied as its default) |
| Volume ramp | "Go to this volume over this time", for fades and ducks |
| Output device | Given by the arbiter; an engine never chooses one and survives the device going away |
| A refused play | A typed outcome, which the arbiter turns into its "activation failed" refusal |
| Focus | Off in every engine; the arbiter's (ADR 0015) |
| Media kind | `mpx_core`'s media kind gains an audio kind. The player's item is built from the descriptor plus the audio facts the now-playing publisher needs (title, performer, cover) |

### The shared player

| Area | Decision |
| --- | --- |
| Slots | One shared player per app, two slots on every platform: a **voice slot** (voice and round items) and a **music slot**, each with its own queue, position, speed and repeat state |
| Platform differences | Live in the arbiter's table (pause, duck, reset, come back or not) and in the policy for what a bar shows, not in the structure. The "one current sound" of Android and the web is the second slot paused, parked or cleared by a verdict |
| Claims | Each slot's audible item files the claim of its kind |
| Views | A row, a bar, a full player and the system controls read a slot's state by item key and send commands: play, pause, seek, speed, next, previous, close |
| Lifetime | Playback outlives the view, the screen and, by policy, the foreground. What leaving the owning screen does is a policy value per platform |
| Test | One state machine; one state × trigger × platform table (play, pause, seek, next, focus lost, route gone, owner closed, item deleted, download failed, an item the platform cannot play) |

### The queue

- Starting an item hands the slot a **queue source**: a window around the
  item, paging in both directions, and events for an item added or removed.
  The source is not tied to a screen, so the queue survives leaving it.
- The queue holds the window and decides what is next by policy: direction,
  reach, unlistened only, autoplay of the next, repeat, shuffle, what
  happens at the end of the list (V-22, V-23, V-36 to V-38).
- Two more seams the host fills: a **listened sink** (an item was played)
  and the store below.

### Speed, position, download

- Speed steps, the speed button and the two speed memories (voice with
  round; music, with its length gate) are policy values (V-25 to V-27). The
  memory goes through a small **store seam** the host backs.
- Position memory for long items goes through the same seam (V-31).
- Whether an item must be whole before it plays is a policy per kind and
  platform (V-21, V-40: voice whole on the phones and the web, streamed on
  the desktop; music streamed), read by the slot and served by the
  transfers seam and the ranged bytes cache.

### Round video on Windows and Linux

Out of scope. `mpx_player` plays no video there; a video backend is mpx's
own effort and serves every video. A round item plays wherever the pool has
a video backend. On Windows and Linux the queue skips round items, the row
shows the preview, and they join the queue once a backend exists. Voice and
music are complete there.

### The now-playing publisher

One publisher takes a snapshot (title, performer, cover, duration, position,
rate, the commands allowed) from whichever slot is audible and sends it to
the platform's surface: the Media3 session, Now Playing, SMTC, MPRIS, the
Media Session API. Commands come back as the same commands a view sends.
Which kinds publish, which commands exist and what keeps playing in the
background are policy values per platform with capability flags (V-34,
V-35; Windows has no seek). A pause from outside is mirrored into the
slot's wish.

### Background

Background and focus rules are per player, no longer one value per backend.
The audio background mode and the media playback service type come with the
background player; the host declares them.

### Exit condition and fallback for the PCM path

The first issue of the playback milestone measures and hears what a
prototype would have: a voice at 1.2×, 1.5×, 2× and 2.5× against the
reference client on the same file; latency from play to sound; seek;
underruns under load; the gain ramp; the output layer when a device is
removed, the default changes or a Bluetooth headset connects; whether it
leaves the session to the arbiter on iOS and macOS; capture through the same
layer; binary size per platform.

| Decision resting on it | Exit condition | Fallback, seams unchanged |
| --- | --- | --- |
| Our own PCM path | A voice at 1.2× to 2.5× is as clean as the reference on the same file; no underruns; device loss handled | Another stretch, or the system player with a decode-to-file step on that platform |

The measuring code stays as the milestone's first tests.

## Why

- A PCM path over one codec gives the same voice at every speed on the four
  platforms whose system players cannot open Ogg/Opus, and it is what the
  desktop reference does for every sound.
- Two slots everywhere make the platforms differ in table cells only, so one
  state machine and one table test cover all four references.
- A queue that pulls from a source keeps mpx free of chats and lets a queue
  outlive the screen that started it.
- One publisher matches the one shape system controls have on every
  platform: a snapshot plus commands, one per app.

## Rejected

| Alternative | Why not |
| --- | --- |
| libmpv on the desktop | Heavy; GPL unless cut down; wants the device for itself; iOS still needs its own path |
| Decoding every voice to a file the system plays | No streaming; a second file per item; full system backends on Windows and Linux anyway |

## Consequences

- `mpx_player` gains platforms: Windows and Linux (audio only, through a
  build hook and FFI, no plugin class) and the web.
- The engine contract suite has two parts; Media3, AVPlayer, the PCM path
  and the web element run the core part.
- A host that wants an audio player with a queue takes `mpx_core` and
  `mpx_player`, and the codec package where its files are Ogg/Opus and the
  system cannot play them.
- AAC and M4A music does not play on Windows and Linux until a decoder is
  added.
- On the web a source that needs a request header is downloaded whole
  before it plays; a URL without one goes straight to the element and the
  browser's cache holds its bytes.

## Unverified

Nothing was built. Sizes and line counts in the research are estimates. The
stretch's sound at 1.2× to 2.5× on Opus voice is unheard. The output
layer's behaviour on device removal, a default-device change and Bluetooth
is unverified on all three desktops, as is PipeWire through the PulseAudio
client. Safari's autoplay rule is read from old posts; playback of an
element never attached to the document is unverified. The bytes cache's
native reader is not built for Windows (voice is read whole there), and the
web has no ranged resources.

## Open in implementation

- The stretch and the output layer by name. The research's candidates are
  Sonic (Apache 2.0) and miniaudio (public domain / MIT-0); the exit
  condition above decides.
- Where the PCM path's output layer lives on iOS and macOS (the tickets
  place the device layer in `mpx_core` for the desktop only).
- A decoder for AAC and the other formats on Windows and Linux; it may come
  with the video backend there.
- Whether Android's speed path changes (the exit condition's hearing).
- `PlayerPool.onSoundOwnerLeftScreen`'s fate once leaving the screen is a
  slot policy.

## Provenance

Audio map (chat_scroll_view `.scratch/audio/`): decisions `10` (playback and
the queue), `12` (the media kind), `17` (backends), `18` and `23` (the PCM
path's exit condition); the feature table `table.md` (rows P and M, V-01,
V-20 to V-44); research `17-desktop-web-backends.md`.

## Related

ADR 0004 (the player), 0015 (the sound arbiter), 0017 (voice recording and
the codec), 0018 (cues and haptics).
