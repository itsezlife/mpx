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
map, 2026-12-25). The PCM path is built and measured on macOS and on the iOS
simulator and stays ([Measured](#measured)); the maintainer's verdict by ear at
each speed is open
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
with pitch kept and writes to one small output layer. It asks for no focus and
no session. By name:

| Part | iOS, macOS | Windows, Linux |
| --- | --- | --- |
| Stretch | Sonic (Apache 2.0), vendored in `mpx_player` | the same |
| Output | an audio unit of `mpx_player`'s own: RemoteIO on iOS, the default or a chosen device's output unit on macOS | the arbiter's device layer (miniaudio, ADR 0015), which pulls the same native player |
| Home | `mpx_player/native/pcm`, compiled by its build hook | `mpx_core/native/device`; the player is the same `native/pcm` without an output, over the system's own threads |

The device layer's library is not used on iOS. Each time it opens a device it
sets the audio session's preferred sample rate and buffer duration, with every
session option turned off too, and on an interruption it stops the device and
waits on the main thread. The session is the arbiter's (ADR 0015). It is also
some 335 KB against 71 KB for the whole path here. macOS shares iOS's code,
so the two are one engine, and the player knows when a sample leaves the
device, which the layer does not tell.

The native player reads through the functions of a codec (`NativeSoundFiles` in
`mpx_core`), so neither Dart nor a busy interface is in the way of the sound.
One thread reads and stretches up to 200 ms ahead; the device's thread takes
without waiting. The output opens and stops on a queue of its own. One that
does not run within three seconds is given up, told as a typed event, and does
not sound later. A device that goes away is told, and the sound goes on in the
default one; whether to pause there is the arbiter's decision.

#### Windows and Linux, as built

Built 2026-12-26. Tests are green in CI over silent devices; it was never heard,
and no app was built there. The same runs on a Mac whose build asks for the
device layer.

| Point | Built |
| --- | --- |
| Engine | `PcmPlayerBackend(layer:, plainFiles:)`, the same engine: only where a player is heard differs (`PcmOutlet`). `layer` is the one the arbiter's hands hold |
| In the layer | A player is a source only while it plays, so the output of a silent app closes. The layer is handed a number, not the player: whichever ends first, also at a hot restart, the other finds nobody |
| Output device | The arbiter's, for the whole mix; an engine's `setOutput` does nothing |
| WAV, MP3, FLAC | `PlainSoundFiles` of `mpx_core`, from the layer's own library; read whole, music too, against V-40 |
| Other types | `PlayerBackends.backendFor` gives none, `SharedPlayer.canPlay` is false, and a play is refused as `PlaybackProblem.unplayable` |
| Ogg/Opus | Streams on Linux; read whole on Windows, where the bytes cache's native reader is not built |
| Position | Steps by the block the device takes, some 10 ms, and is ahead by what the device holds: the layer does not say when a sample leaves |
| No output | Refused, as a play the system does not allow; also when the device hangs for three seconds (ADR 0015) |
| Compiler | Visual Studio 2022 17.5 or later: the path uses the atomics of C11 |

### Seam changes

| Change | Detail |
| --- | --- |
| Readiness without a picture | An audio-only item reaches `ready` with no texture and no video size. The engine contract suite splits into a core part and a picture part |
| Pitch kept | "The voice keeps its pitch: it does not rise with the speed. A platform may lower it by a constant share above normal speed." The second sentence admits V-28: the Android reference plays at 0.98 of the pitch above 1×, copied as that platform's default |
| Volume ramp | "Go to this volume over this time", for fades and ducks |
| Output device | Given by the arbiter; an engine never chooses one and survives the device going away |
| A refused play | A typed outcome, which the arbiter turns into its "activation failed" refusal |
| Focus | Off in every engine; the arbiter's (ADR 0015) |
| Media kind | `mpx_core`'s media kind gains an audio kind. The player's item is built from the descriptor plus the audio facts the now-playing publisher needs (title, performer, cover) |

#### Built as

Built 2026-12-26 in `mpx_core` and `mpx_player`.

| Point | Built |
| --- | --- |
| Without a picture | `PlayerBackend.create(use:)` takes a `PlayerEngineUse`, fixed for the engine's life: whether it has a picture, and whether it goes on in the background (null: what the backend does). Without a picture the platform makes no texture and decodes no video track, whatever the file holds |
| Contract | `PlayerEngineContract.run` is `core` and `picture`. Media3 passes the core part on a phone with an Ogg/Opus, an MP3 and an M4A file, sound alone |
| Ramp | `PlayerEngine.setVolume(over:)`, one platform call. The steps are made on Media3's playback thread and on a queue of its own on Apple, not on the main thread, which is also the UI isolate's |
| Output | `PlayerEngine.setOutput(SoundOutput)`. Only macOS follows a device. AVPlayer fails some seconds after its device is gone, so it is sent back to the system's choice as soon as that happens, and to the device again when it returns |
| Refused play | `PlayerState.isRefused`, with the wish to play cleared. Whoever holds the claim answers `SoundAnswer.refused`; the arbiter ends the claim with `activationFailed` and gives back what it displaced |
| Resolver | `PlayerEngineTable`, an ordered list of rules with a preset per platform; the first rule about an item counts, and one without an engine says "no backend". `PlayerBackends` finds the backend by it |
| The PCM path's output | `PcmSoundOutput` makes a player known to the arbiter's native side on iOS and macOS, so it is paused by an armed event and released before the session is turned off |
| The PCM path's engine | `PcmPlayerBackend` (`native.dart`), given the codec (`NativeSoundFiles`), the bytes cache and the arbiter. The core part of the contract has run on macOS and the iOS simulator |
| A file on its way | `NativeSoundStreams`, a codec that can, takes a `NativeSoundBytes`: native code asks for a range, gets what is there, and is told at once when its first byte is not (`waits`); it never blocks a thread. The PCM path fills it from the bytes cache's native reader, the video players' own, so there is one sparse file and one plan of fetching. Its thread stops at a hole and tries again only when told that bytes landed |
| Buffering | The output takes silence at a hole, after a fade of 5 ms, and the position stands; the state is `buffering`, still wanting to play. It goes on once about a second of the file is there past the hole, by its average rate, so a slow connection gives no scraps |
| A seek into what is not there | Fetches there and leaves the hole; Ogg has no index, so the search for the place asks for a few parts on its way. A seek back to what is there plays at once |
| Bytes that do not come | A fetch that failed fails the engine only when the player stands at what is missing; what is there is played out first. A file that became another one on the server fails it at once. Playing it again is a new engine, over the bytes that are kept |
| What opening reads | The start, and the last 64 KB, where the length is: a voice under some 100 KB is nearly whole by then |
| Slow connections | The cache writes what came every quarter of a second, not only in pieces of 64 or 256 KB: a piece can be a whole voice |
| "Must be whole" | `SharedPlayerPolicy.needsWhole` says when the slot makes the engine, not how the engine reads: it streams whatever it is given, and a file that is whole opens from the cache at once. A file on the device, and one whose host gives the backend no `NativeRangedReaders`, is read whole into memory |
| What is buffered | The shares of the bytes that are there, as shares of the length |
| Pitch above 1× | The PCM path takes no `pitchWhenFaster`: its voice has the pitch it was recorded with |
| Position at a change of speed | Never goes back; it can go ahead by what the output still holds at that moment (some 20 ms) |
| After a pause | The position goes on by what was on its way out (some 20 ms), then stands |
| A reset of the sound service | The backend listens to the arbiter's reset, told once the session is set up again, and every player opens a new output and goes on in it. The old one dies without a word |
| A lost output | The output's word names it by an id that is used once, looked up under a lock, and closing takes the id away first. A word that comes late finds nothing: neither freed memory nor a newer output at the same address |
| A device's id | On macOS both engines take the system's id and the device layer's (its bytes in hex) alike |
| Sound alone on AVPlayer | MP3, M4A and FLAC of 12 s pass the core part of the contract, play, seek both ways, end and loop through the bytes cache's reader, on macOS and the iOS simulator. The system makes up a type for `audio/m4a` and `audio/x-flac` that no player opens, so they are read as `audio/mp4` and `audio/flac` |
| A reset under AVPlayer | Not handled: the system wants its players made anew, which no engine does yet |

#### The web, as built

Built 2026-12-26: `WebPlayerBackend.inBrowser`, a backend like any other.

| Point | Built |
| --- | --- |
| Elements | One `<audio>` for everything without a picture and one `<video>` for the rest, made at the first need and kept. They sit in the page unseen, since some browsers decode nothing outside it |
| Several engines | The element goes to the engine told to play. The one that had it stands where it was, with its position, and takes the element back at its next play. One that only prepares waits while another plays. Two sounds at once are not possible; the web's arbitration never asks for them |
| A touch | The element is loaded inside the call that plays, also while the source is still being looked up, which is what a browser that unlocks elements one by one goes by. Read, not tried: Safari was not run |
| Source | A URL without headers goes to the element; one with headers is fetched whole through the bytes cache and played from a blob |
| No Ogg/Opus | `WebPlayerBackend.decoded` has the codec decode the file, whole, to a WAV blob for the same element: about 5.5 MB a minute of one channel, kept by the browser in parts of ten seconds |
| Refused play | `NotAllowedError` is `PlayerState.isRefused`; every other rejection is no failure or comes as the element's error |
| Picture | Flutter has no textures on the web, so the frames of the `<video>` are taken as images while a view shows them, and `PlayerPicture` draws those. The page must be allowed to read the file: another server without CORS fails the engine |
| Louder than the file (V-33) | `PlayerEngineUse.loudest`. The element's sound is led through a gain of the page at the first volume above 1, once the audio context runs. That is for the element's life, and a file the page may not read is silent there: such a file is asked for with CORS, and when that is refused it plays at 1 on a new element |
| Ramp | Steps of 10 ms on the page's one thread: a busy page holds them up |
| Pitch, output | The browser's: pitch kept, no device chosen |

### The shared player

| Area | Decision |
| --- | --- |
| Slots | One shared player per app, two slots on every platform: a **voice slot** (voice and round items) and a **music slot**, each with its own queue, position, speed and repeat state |
| Platform differences | Live in the arbiter's table (pause, duck, reset, come back or not) and in the policy for what a bar shows, not in the structure. The "one current sound" of Android and the web is the second slot paused, parked or cleared by a verdict |
| Claims | Each slot's audible item files the claim of its kind |
| Views | A row, a bar, a full player and the system controls read a slot's state by item key and send commands: play, pause, seek, speed, next, previous, close |
| Lifetime | Playback outlives the view, the screen and, by policy, the foreground. What leaving the owning screen does is a policy value per platform |
| Test | One state machine; one state × trigger × platform table (play, pause, seek, next, focus lost, route gone, owner closed, item deleted, download failed, an item the platform cannot play) |

#### Built as

Built 2026-12-26: `SharedPlayer` and `PlaybackSlot` (the contract),
`PolicySharedPlayer` (the one machine), `SharedPlayerPolicy` (a preset per
platform). `FakeSharedPlayer` and `SharedPlayerContract` are in `testing.dart`;
the contract runs over the fake and over the machine under all four presets. The
state × trigger × platform table has a case per row in
`test/shared/shared_player_table_test.dart`, and what the slots do to each other
one per platform in `shared_player_arbiter_test.dart`, over the real arbiter.

| Point | Built |
| --- | --- |
| No platform in the machine | A difference is a value of the policy or a verdict of the arbiter. Closing a voice so ends only the voice, and the arbiter says whether the music plays, stands or is gone |
| Item | `PlaybackItem`: a key (owner and id), the kind, the media key, the MIME type. No title and no cover: the publisher takes those from the host by the key |
| Claim | Handed from an item to the next of its kind, so nothing sounds between two voices of a queue. Another kind files its own before the old one is given up |
| An item that must be whole | Files its claim once it is, so music plays on through a download |
| A start refused | Told by `SharedPlayer.refusal`, each time anew. The item leaves the slot, or never entered it; one that was heard before stays, paused |
| A failure | A state of the slot, with a problem; the claim is given up, and playing it is a new try |
| Position | Read while painting (`PlaybackSlot.position`). A state carries where it was as the state came, so a publisher needs no ticks |
| Engines | The slots make their own through `PlayerBackends`; they are not the pool's and do not count in its budget |
| Picture | `PlaybackSlot.picture`, shown by `PlayerPicture`, which `PlayerView` is built of |
| Queue | `PlaybackQueue` says which item is beside one, whether that is still being fetched, and hears where the slot is. `PlaybackList` is the simple one; see The queue |
| Leaving | `SharedPlayer.leaveOwner` with `SharedPlayerPolicy.whenOwnerLeaves`. The pool's `onSoundOwnerLeftScreen` stays as it is, for the videos of the pool alone: a view tells that one, and a slot has no view |
| Pitch (V-28) | `PlayerEngineUse.pitchWhenFaster`, applied by Media3 |
| Voice boost (V-33) | The policy lets a voice on the web go to 2, told to the engine as `PlayerEngineUse.loudest`; only the web's can |
| Zero volume (V-33) | A value of the policy. Nothing here reads the system's volume |
| A volume key (P-45) | `SharedPlayer.volumeKeyPressed` picks from the host's list of what is on the screen, by `SharedPlayerPolicy.volumeKey`; the host starts it. The key comes from the seam `PlaybackVolumeKeys`. `KeyboardVolumeKeys` hears it on Android, where Flutter's engine hands it on, and a press that was used does not change the volume. On iOS an app is not given the key: the reference listens to a private notification, the public ways (the session's volume observed, the camera's capture interaction) miss presses at the ends of the scale or need a camera. The rule is there, a host may feed it, mpx reads nothing |
| The level (P-51) | See below |

#### The level of what plays

`PlaybackSlot.level` tells how loud the sound is now, read only while somebody
listens to it. `SharedPlayerPolicy.level` is the rule: which kinds, how often, how
many samples, and what is made of them. A host may write its own.

| | Android | iOS | Desktop, web |
| --- | --- | --- | --- |
| Rule | `PlaybackSpectrumRule`: loudness and six bands | `PlaybackPeakRule`: the peak | None; the row draws its waveform |
| Of | Voice and music | Voice | n/a |
| Every | 64 ms | 25 ms | n/a |
| Read from | An audio processor in the player | The PCM path's own samples | The PCM path can, if a host sets a rule |

- **An audio processor and not the system's visualizer**, which needs the
  permission to record.
- **What it cannot do**: AVPlayer gives nobody its sound, so an AAC voice and a
  round video on iOS have no level, nor has the browser's element. On Android the
  sound is read before the output holds it back, so the level is ahead of the ear,
  by what the output buffers. The reference delays its drawing by 130 ms; that is
  the view's.
- The output took some 260 ms of sound at once. The windows of it are told one
  after another, 64 ms apart, and one due later than 300 ms is left out. Since
  the amendment of 2026-12-27 the playback loop runs at its fixed interval
  (Media3's dynamic scheduling is off, as in the reference): with it on, the
  position moved in steps of about 250 ms too.
- **The samples are read with their two bytes the other way round**
  (`byFinePart`, amended 2026-12-27). The reference copies the little-endian
  sound into a buffer that reads big-endian. Its floor of 0.4 and its strength of
  30 fit only that: read right, speech at full scale has a loudness of 0.15 at
  most, all of it silence to the rule; read so, about 0.6, and other bands each
  time. The first version read them right, and the picture stood still.
- The reference reads its samples interleaved, so half of its window is the old
  one. That is not copied: both channels are mixed.

Checked muted on 2026-12-27: 71 levels in 4.5 s on the phone and 75 on the
simulator, with the Android rule and no floor; none once nobody listened.

### The queue

- Starting an item hands the slot a **queue source**: a window around the
  item, paging in both directions, and events for an item added or removed.
  The source is not tied to a screen, so the queue survives leaving it.
- The queue holds the window and decides what is next by policy: direction,
  reach, unlistened only, autoplay of the next, repeat, shuffle, what
  happens at the end of the list (V-22, V-23, V-36 to V-38).
- Two more seams the host fills: a **listened sink** (an item was played)
  and the store below.

#### Built as

Built 2026-12-26: `PlaybackQueueSource` (the seam), `PlaybackSourceQueue` (the
queue), `PlaybackQueuePolicy` (rules per slot, a preset per platform),
`PlaybackListenedSink`, `PlaybackScan`. The table is
`test/shared/playback_source_queue_test.dart`, a case per row.

| Point | Built |
| --- | --- |
| The source | One question, a page beside an item on one side, or from an end. Items stand in time order; the source says which of two is older, so an item that comes needs no neighbour named. One that comes past what the queue holds is left to the pages |
| Paging | By the queue, never by a view: a page once fewer than the margin are left on a side. A page answered after the list changed is asked for again |
| Waiting | At the end of an item whose next is still being fetched the slot is loading, silent, on its claim. The user's "next" waits too, and the item plays on meanwhile |
| Going round | The other end of the list is fetched as its own end comes near, as a second part that joins the first when they meet |
| Order and repeat | Of the slot, as its speed is: they hold for the coming queues and are asked with each step. Keeping them over a restart is the host's |
| Shuffle | One order drawn from the item on; what comes joins its end, an item picked is put after the one left, and so "previous" needs no history |
| Unlistened only | By how the queue was started; passed over, or the end. An item that was played from the queue is never left out |
| Listened sink | Told three moments (asked, playing, progressed); which one counts is the host's |
| Fetching ahead | `SharedPlayerPolicy.fetchesNext`, by the slot over the transfers seam, with a gate the host answers (a network rule). One the user cancelled is not started again |
| Held "next" and "previous" | `PlaybackScan` over a slot, by the rule in the queue policy; back is silent |

### Speed, position, download

- Speed steps, the speed button and the two speed memories (voice with
  round; music, with its length gate) are policy values (V-25 to V-27). The
  memory goes through a small **store seam** the host backs.
- Position memory for long items goes through the same seam (V-31).
- Whether an item must be whole before it plays is a policy per kind and
  platform (V-21, V-40: voice whole on the phones and the web, streamed on
  the desktop; music streamed), read by the slot and served by the
  transfers seam and the ranged bytes cache.

#### Built as

Built 2026-12-26: `PlaybackSpeeds`, `PlaybackPositionRule` and
`PlaybackReportRule` in `SharedPlayerPolicy`; the seams `PlaybackStore`,
`PlaybackHeardSink` and `PlaybackCoverResolver`. The tables are
`test/shared/shared_player_memory_test.dart` and `shared_player_heard_test.dart`.

| Point | Built |
| --- | --- |
| The store | Answers at once, as it is asked in the call that plays an item: the host reads before it makes the player, and writes behind |
| A speed | Of a slot, rounded to the step before it is played, so what is shown, played and kept are one number |
| The length gate | The chosen speed stays the slot's; an item under the gate, or of a length nobody knows yet, plays at 1 and its state says 1. It takes the speed as the length comes |
| The other speed | The last that is not 1, kept beside the speed, for a control that only turns "faster" on and off |
| A place | Kept while the item plays, or only as another takes its slot, by the rule. Forgotten at the end, on deletion and outside the rule's band. A place asked for goes before it |
| Heard ranges | In the item's own time, in the order heard; a seek, a pause, a stall or a verdict ends one, and a scan is not heard. Reported as the item leaves, ends or repeats, or after a minute of silence, from three seconds on. All kinds are reported: the host picks |
| Cover resolver | The seam alone; the host's lookup for the now-playing publisher asks it |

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
V-35; the preset of Windows offers a seek, a deliberate deviation, below). A pause from outside is mirrored into the
slot's wish.

#### Built as

Built 2026-12-26, without a platform: `NowPlayingPublisher` over the seam
`NowPlayingSurface`, `NowPlayingPolicy` with a preset for Android, iOS, macOS,
Windows, Linux and the web. The tables are `test/now_playing/`.

| Point | Built |
| --- | --- |
| The slot | `SharedPlayer.foremost`, for the texts and for the commands alike. A voice that stands keeps the entry from music that sounds (desktop), so a second press of a key acts on the same item |
| The surface | Is given one state, hidden or shown; it offers what the state lists and brings commands back. It never moves a player and never touches the app's sound |
| Once per change | One start moves both slots several times; they are read once it is over, in a microtask |
| Position | Told with a change and when it jumps by more than a second (any amount while the item stands, or after a seek from outside); the surface counts on by the rate, which is the real speed and 0 while nothing sounds |
| Controls offered | The policy's for the item's kind, and what the surface says its system can do; next and previous go without a neighbour on the desktop |
| Commands | Checked against the player as it is when they come. One that is not offered does nothing and is answered so |
| Stop | Closes the slot on every platform that has it; on Android it is also the entry swiped away |
| Texts and cover | The host's, looked up by item and followed while the item is shown; a cover is a file, bytes or an address |
| Locked app | Hidden on the desktop, by the policy; the host says when |
| Background | The state names what is to stay awake, the app or the screen, by the kinds that are on in either slot, also while nothing is shown. The Android preset asks for the app, which its service answers; iOS and the web ask for nothing, their session and tab do it |
| iOS and macOS | `AppleNowPlayingSurface`; see below |
| Android | `AndroidNowPlayingSurface`; see below. Both share one channel and one Dart side, `ChannelNowPlayingSurface`, which is not public |
| The web | `WebNowPlayingSurface`, over the page's media session; see below |
| Windows | `WindowsNowPlayingSurface`, over the system media transport controls; see below |
| Linux | `LinuxNowPlayingSurface`, over MPRIS on the session bus; see below |
| The system's own doing | An engine that is paused or played by nobody here (a media key the page has no handler for, a player that stops with the app in the background) moves the slot as its user would: a pause makes the claim silent; a play is stood first and sounds only on a verdict |
| Not here | A video that takes the controls over (a viewer, picture in picture): videos are the pool's |

#### On iOS and macOS

| Point | Built |
| --- | --- |
| The entry | The system's now-playing info: texts, length, position, the real rate and the speed beside it. macOS is told the state as well, since it has no session to tell it by; loading is told as paused |
| Commands | The system's command center: play, pause, toggle, stop, previous, next, position, skip, repeat, shuffle and speed. What a state does not offer has no handler and is disabled; at the end every command is left enabled and without a handler |
| The system's answer | A command is answered as taken at once, since the system wants it there and then: the publisher decides after |
| A speed | The system has it in single precision; it comes back as the offered one it means |
| The cover | Goes over the channel only when it is another one. It is read and scaled to 640 pixels off the main thread; one that comes late neither moves the position back nor shows with another item |
| Awake | macOS: an activity for the app and one for the screen. iOS: the screen's idle timer; nothing can be asked for the app, which its sound keeps going |
| The session | Not touched, and a test reads the sources for it |
| Several | The surface attached last has the entry, also after a hot restart |

Checked on macOS and an iOS simulator by reading both centers and handing the
command center its events. The simulator suspends no app, so a song that went on
for a minute behind another app says nothing of the background mode. Not checked
on an iPhone: the lock screen and Control Center as drawn, a headset's buttons,
CarPlay, playback under a locked screen; nor the media keys of a Mac.

#### On Android

| Point | Built |
| --- | --- |
| The session | One Media3 session for the process (`MpxNowPlaying`), made at the first state and never released, whatever services and engines come and go: a session per item pauses other players and mutes the sound on some devices. With nothing shown it is idle and empty |
| Its player | `NowPlayingPlayer` plays nothing: it holds the last state and counts the position on. A command is sent to Dart, and its state is told before the answer, since the session shows nothing new while a command is open; after 2 s it stops waiting |
| Commands | Play, pause, stop, previous, next, position, skip, repeat, shuffle, speed, open. Shuffle, repeat, skip and stop are buttons of the app's own from Android 13 on, where the system draws the entry from the session |
| The entry | Our own notification, not the library's: the library's follows a player in the service, and leaves with it. It is posted again only when something but the position changes, since the system drops the updates of an app that posts many. Put away it is `stop` |
| The service | `MpxPlaybackService` is in the foreground while a state asks for the app to stay awake, and `staysFor` (10 minutes) after a pause: out of its user's sight an app may be refused a new one, so a song paused on the lock screen could not go on. With the entry gone it stops at once. `ServiceLife` decides, with tests of its own |
| A service that is refused | The entry is shown without it; it is asked for again with the next state and when the app is back in sight |
| Nothing shown but awake | The service shows the app's name alone (a kind the policy does not show, or a locked app) |
| Not declared | The entry is shown, nothing keeps the app awake; the log says so once |
| Open | The app's launch intent with a mark, so it works in every host; offered only with an `onOpen` |
| The screen | A flag of the app's window, taken back only where it was set here |
| The look | `AndroidNowPlayingLook`: icon, buttons and their order, words, channel, how long it stays |
| Players of the pool | No longer attach themselves to the service: only the publisher feeds it |

Checked there: a pause of the system's media session service pauses the slot and
its player; out of sight a kind of `SharedPlayerPolicy.inBackground` plays on, and
one that is not is paused by its backend and its slot with it.

Checked on one phone with Android 16 through a controller of the session and the
app's own notification. Not checked: the entry and the lock screen as drawn, a
headset's and Bluetooth buttons, minutes with the screen off, a tap on the entry
from out of sight, other makers' phones, older versions.

##### The library of a car

| Point | Built |
| --- | --- |
| One session | The same as the notification's, as a library session; the service is a `MediaLibraryService`. A second session for the car would never hear what plays |
| The host's part | `PlaybackLibrarySource`: folders by path. A folder of items is a `PlaybackQueueSource`, so what is listed is also what plays on; titles come from the publisher's lookup. No folder is known to the player |
| Pages | A car asks by number, a queue source by item: the last item of each page is kept. Who knows no pages gets the first 100 |
| Names | A folder's is its path, so it opens again after the app was closed; an item's has its owner too, and is good until the source changes |
| Start | An item chosen is played by Dart through `onPlay`; the session's own playlist stays the one entry |
| Who may look | The service is open to every app: the host's list of packages (a car's and the assistant's by default), the app itself, and those the system trusts with all media. A package name is all that is checked of the listed ones, not its signature |
| Locked | The source answers with no folders and notifies; what was given before does not play any more |
| Covers | 128 pixels, inside the answer; an address is left to the car |
| Before the app has opened | A question waits 10 s for a surface. The library lives in the app's Flutter engine: with the app not running a car finds an empty one, unless the host starts an engine by itself |
| Not here | Search, by voice too, and playing on what was last played without the app |

Checked through the system's media browser and the library's own, inside the
example. Android Auto itself was not run, neither in a car nor on its desktop
unit.

A pause that comes back by itself keeps the app awake on every platform: an app
asleep could not play on after a call.

#### On the web

| Point | Built |
| --- | --- |
| The entry | The page's media session: texts, the picture, playing or paused, length, position and speed. Loading is told as paused. The speed stays the item's while it stands, since a rate of 0 is refused, and the state stops the clock. No length, no position |
| Commands | A handler for each action of the controls offered, none for the rest. What this browser does not know is asked once, by setting it, and is not offered |
| A skip | The browser's own amount when it names one, else the policy's: 10 s |
| The picture | Handed over with the texts, and only when either is another one. One in memory is a blob address, let go of after the next is there |
| Awake | The tab lives while it sounds. The screen by the page's wake lock, taken again when the page is seen again; the preset does not ask for it |
| Several tabs | Each has its own session, and the browser picks. A start in one pauses the other over the arbiter's channel, and that one says paused. It keeps its entry, so it can be played on from there |
| Several surfaces | The one made last has the session, also after a hot restart |

Checked in headless Chrome by reading the session back and calling the handlers
the page registered. Not checked: the controls as a person sees them, a real
media key, Safari and Firefox.

#### On Windows

| Point | Built |
| --- | --- |
| The native side | C++ over the system's own headers, `native/now_playing/windows`, compiled by the build hook; no plugin class |
| Its thread | An entry has a thread of its own with a message loop and a window nobody sees, to which the system ties the controls. The app's threads never wait for the system, and it needs no window of the app's |
| The entry | Title, performer, album, picture, playing or paused, length, position, speed, repeat, shuffle. Loading is told as paused; hidden is closed, cleared and disabled |
| Commands | Play, pause, stop, previous, next are buttons with a flag. Position, repeat, shuffle and speed have none: the system offers each while somebody listens for it, so the listener comes and goes with the control. They are posted to a Dart port, so a press after a hot restart reaches nobody and breaks nothing |
| Seek | The system has it (below). The preset offers it, by the maintainer's decision of 2026-12-26; a host turns it off with `copyWith` |
| Open | A click on the entry activates the hidden window; that is told as `open`. The host brings its own window to the front |
| The picture | Bytes and files as a stream, an address by the system itself |
| Awake | A power request for the app (execution) and one for the screen (display) |
| Not offered | Volume and a skip by an amount: the system has no such command. Its fast forward and rewind are not a skip |
| Several | Each surface has its own window and its own entry. After a hot restart the one of before is closed by a finalizer; not checked |

**H-48, whether "no seek" is a limit of Windows: it is not one of its API.** The
desktop reference leaves its setters for position and rate empty. In CI another
process reads our length, position and speed back from the system, sees a seek
offered exactly while a state offers it, and a position it asks for arrives. What
the panel of a Windows desktop draws of it is not seen.

**The preset offers it: a deliberate deviation from the reference (the maintainer,
2026-12-26).** The reference has no seek there because it left the setters empty,
not because the system refuses one, and every other desktop preset has it. On every
platform the publisher offers a seek only while the item's length is known. What is
played once never comes this far: it plays on a player of its own, which no
publisher shows.

#### On Linux

| Point | Built |
| --- | --- |
| The bus client | The `dbus` package (MPL-2.0), in pure Dart: no native code, no thread. The bounds reach over 0.7 and 0.8, since other plugins are on either |
| The entry | One object with the two interfaces of a media player, on the bus while something is shown. Hidden, the name is given back: a paused player that is hidden is no player |
| Its name | The Flatpak's or the Snap's id, which may take no other; else the host's; else the executable's. A second process has its process id behind it |
| Changes | Told by name, once per state, only those that differ; repeat and shuffle are not there at all while not offered, as the specification has it. A position is told when it differs by more than 100 ms from what a client counts on by itself |
| Commands | All of the seam. A position of an item that has gone, or outside of it, does nothing. "Quit" is `stop`. A rate of 0 is a pause. An amount to skip by is a seek where only seek is offered |
| Raise | Not under Wayland, where an app cannot bring itself to the front, unless the host says it can |
| The picture | An address. One in memory is a file in the user's runtime directory for as long as it is shown. The reference puts the picture itself into the address; not every desktop reads that, and it makes a message as large as the picture, which the client does not write in parts |
| Awake | The desktop portal's inhibition, `suspend` for the app and `idle` for the screen, asked for beside the entry since a portal may take long to answer. For the screen the screen saver service where there is no portal; the reference resets the X server's timer there |
| Several | Each has its own connection and name. After a hot restart the one of before goes with its connection; not checked |
| No bus | Nothing is shown and nothing fails |

Both are **tested in CI and never seen by a person; no app was built.** Linux: the
contract and more over a real `dbus-daemon` of its own (`dbus-run-session`), read
and called by another client, and by `playerctl`; the portal and the screen saver
are the test's own. Not checked: a desktop's panel, a media key, a real portal,
inside a Flatpak or a Snap. Windows: another process reads the system's list of
media sessions and its power requests, and presses through that list. Not
checked: the panel as drawn, a media key, a click on the entry.

### After the sound service was lost

iOS may lose its sound service, and every player made before is dead. The
arbiter tells it once the session is set again. The players of the PCM path open
new outputs; those of the system are made anew at their position, with their
wishes. `NativePlayerBackend` hears it from the arbiter the host gives it, or from
its own.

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

#### Measured

2026-12-26, a debug build with the native code optimised, output muted, while
other work ran on the machine: an M-series Mac with macOS 26.6 and its iOS 26.4
simulator. The input is the codec's own golden file, repeated. "First sound" and
"last sound" are when the sample leaves the device by the system's own times.

| Median (p95, worst), ms | macOS | iOS simulator |
| --- | --- | --- |
| Open and play: first sound | 46 (48, 384) | 34 (37, 192) |
| Play with the output at rest: first sound | 43 (46, 65) | 32 (33, 34) |
| Play with the output running: first sound | 32 (39, 39) | 18 (22, 23) |
| Pause: last sound | 38 (43, 43) | 21 (27, 27) |
| Seek while playing: first sound from there | 37 (39, 39) | 20 (23, 23) |
| Of that, reading and stretching | 0.3 (0.4, 2.4) | 0.6 (1.5, 1.6) |
| Change of speed: sound ready | 0.4 (0.5, 0.6) | 0.8 (1.9, 2.3) |
| A lost device: silence | 97 (104, 104) | 21 (32, 32) |

The worst first sound is the first of the process, when the system's sound
service is reached.

| A minute at each speed | macOS | iOS simulator |
| --- | --- | --- |
| Underruns at 1, 1.2, 1.5, 2 and 2.5 | 0 | 0 |
| Position against the output's clock, at most | 0.04 ms | 0.01 ms |
| Output's clock against the device's, at most | 1 ppm | 2 ppm |
| Reading and stretching, of a core, 1 to 2.5 | 0.3 to 1.0 % | 0.7 to 1.6 % |
| In the device's thread | 0.05 % | 0.06 % |
| Underruns in 20 s at 2.5 with every core and the interface busy | 0 | 0 |

- **Speed.** Lengths are right within one block and pitch within 1.5 Hz of 150
  from 1.2 to 2.5; no jump between samples is larger than in the source. Levels
  of a synthetic speech file are within 0.3 dB of a second stretch (FFmpeg's
  `atempo`) at each speed. There is no reference recording to set it beside.
- **Session.** On iOS the category, mode and mixing are the same before,
  during and after a play; the arbiter turns the session off afterwards.
- **Size**, one arm64 library, stripped: 71 KB for an iPhone, 55 KB for a Mac
  (15 to 16 KB compressed); the stretch is 12 KB of it.
- **The device layer** plays the same player on macOS with no underrun.

Media3 with sound alone, a debug build on a phone (SM-S938B, Android 16), played
60 dB down through the loudspeaker, 15 runs a file. "First sound" is when the
system says it leaves the device:

| Median (p95), ms | Ogg/Opus voice | MP3 | M4A |
| --- | --- | --- | --- |
| Open and play: first sound | 226 (336) | 249 (275) | 206 (243) |
| Play after a pause: first sound | 170 (185) | 168 (177) | 166 (176) |
| Seek while playing: first sound from there | 113 (128) | 113 (122) | 111 (120) |

Each file played to its end, in its own length, with no surface, and at 2× twice
as fast. Run twice more on that phone later the same day: open and play 134 to 162 ms
(median), play after a pause 90 to 98, a seek 108 to 115 as before. The first two are
quicker with no change to this path in the package; the cause is not known.

| Exit condition | Verdict |
| --- | --- |
| No underruns | Held on both |
| Device loss handled | Held: a real device taken away on macOS, a made-up loss on the simulator |
| As clean as the reference at 1.2× to 2.5× | Held by measure; by ear open, the maintainer's |

The fallback is not taken. The commands for the pass by ear are in
`mpx_player/example/README.md`.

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

Not checked on a real iPhone: latency, the processor's load, Bluetooth, the
receiver, a call's interruption, the silent switch, the background and a reset
of the system's sound service. On a Mac a change of the default device and
Bluetooth are not checked: that would have changed the maintainer's own
settings. Capture through the device layer is not checked on a Mac, which would
ask for the microphone. The stretch's sound is unheard, and so is a song on
AVPlayer. On Windows and Linux
the PCM path is not measured and not heard, and PipeWire through the PulseAudio
client is unverified. Safari's autoplay rule is read from old posts; playback of an
element never attached to the document is unverified. Streaming on the PCM path
ran on macOS and the iOS simulator against a local server that holds bytes back,
muted, and on no slow network. The bytes cache's
native reader is not built for Windows (voice is read whole there), and the
web has no ranged resources.

## Open in implementation

- A decoder for AAC and the other formats on Windows and Linux; it may come
  with the video backend there.
- Whether Android's speed path changes. It stays on Media3 unless the pass by
  ear shows a difference; nothing was measured on Android.
- Who reads the system's volume for the notice at zero volume.

## Provenance

Audio map (chat_scroll_view `.scratch/audio/`): decisions `10` (playback and
the queue), `12` (the media kind), `17` (backends), `18` and `23` (the PCM
path's exit condition); the feature table `table.md` (rows P and M, V-01,
V-20 to V-44); research `17-desktop-web-backends.md`.

## Related

ADR 0004 (the player), 0015 (the sound arbiter), 0017 (voice recording and
the codec), 0018 (cues and haptics).
