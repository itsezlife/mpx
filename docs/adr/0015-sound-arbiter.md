# ADR 0015: The sound arbiter

One **sound arbiter** per app decides who sounds. A participant never touches
the platform's sound state: it files a typed **sound claim**, gets a handle,
obeys the **verdict** the arbiter gives it and disposes the handle when done.
The arbiter reads one pure table, arriving kind × holding kind × platform,
whose per-platform presets are the reference clients' behaviour cell by cell.
Only the arbiter touches the iOS session, Android focus and communication
device, the desktop's devices and the web's cross-tab pause. The table, the
list of holders and the verdicts are pure Dart; the platform side is native
hands that apply a decision and report normalised system events. It lives
whole in `mpx_core`. The player pool becomes one of its clients.

**Status**: Proposed (2026-12-26; decided with the maintainer in the audio
map, 2026-12-25). Provisional until the exit condition is heard on both
phones and measured on a real iPhone: measured so far on an Android phone, macOS
and the iOS simulator, see [Measured](#measured)
**Relates to**: 0001 (amended: the arbiter in the core), 0004 (amended: the
pool is a client), 0007 (amended: the microphone's claim), 0016, 0017, 0018

## Context

Every sound in an app (video, voice and round messages, music, voice and
round recording, short interface sounds, in-app notification sounds, a call
the host brings) competes for one platform resource, and no two platforms
model it alike: one session per process on iOS, per-player attributes plus
focus on Android, nothing on the desktop, the browser's own rules on the
web. Today only `mpx_player` makes sound, and its pool is the audio owner
(ADR 0004). Nothing outside the pool can see who holds the sound, the iOS
session has no owner, and no owner could live in `mpx_player` or
`mpx_capture`, since ADR 0001 allows no edge between them. Of the four
reference clients only iOS has a real owner (a stack of holders on its own
queue); Android keeps sounds apart by system focus, an in-app broadcast and
direct calls; the desktop arbitrates in-app only over one mixer; the web by
one controller's bookkeeping and a cross-tab event.

## Decision

### Claims

| Part | Values |
| --- | --- |
| Kind | video sound, voice message, round message, music, voice recording, round recording, recorded preview, short sound, in-app notification sound, call (the host's) |
| Needs | a microphone or not; the output it wishes (system, speaker unless a headset, earpiece, a named device). Not whether it outlives the screen or the foreground: the platforms ask that of the player and its service, never of the sound (`PlayerEngineUse.playsInBackground`), so no hand had anything to do with it |
| Lifetime | filing returns a handle; the participant disposes it |

- A **short sound** is a passing claim: it never displaces a holder and never
  changes what a holder set up. Its cell says play, play and duck the others
  for its length, or stay silent (ADR 0018).
- A **call** is a kind a host files. While it holds, playback follows the
  table and a recording is refused with the "call in progress" reason. The
  call itself is out of scope: the arbiter leaves it a place, nothing more.
- User settings the references read ("pause music while recording", "pause
  music while playing media") are inputs to the table that the host
  supplies. The arbiter stores none.
- An **in-app notification sound** is filed by a host's cue binding. Whether
  it sounds at all during a recording or a call is the host's notification
  policy, which reads "who sounds now" as an input; the table's cell for
  that claim is only the backstop (resolution R3 of the handoff).

### Verdicts

| Verdict | Meaning |
| --- | --- |
| Go on | Nothing changes for the holder |
| Go on at a level | A duck, with the fades the cell names |
| Pause | The holder pauses |
| Stop | The holder ends; a recording stops into its preview |
| Wait | The arriving claim does not sound yet |
| Refused | With a typed reason: a call is on, the microphone is taken, activation failed |

The same cell says what happens when the interrupter leaves: come back
playing, come back paused, or nothing. The holder carries the verdict out
and answers; the arbiter waits for the answer before it lets the next one
sound. A refusal goes back to the caller, which shows it on its own surface.

### The table

One pure function of (arriving kind, holding kind, platform, the host's
inputs). System events enter it as arrivals: an interruption and its end,
focus lost for good or briefly, a duck request, a route gone, media services
reset, another app playing.

- The per-platform presets are taken from the reference cell by cell: the
  arbitration rows (A-01 to A-29) and the policy values V-01 to V-07, V-20
  and V-32 of the audio map's feature table. A host may replace a preset or
  single cells.
- The table test has one case per cell and is checked against those rows.

The presets in outline (the feature table holds every cell and its source):

| Arriving over holding | Android | iOS | Desktop | Web |
| --- | --- | --- | --- | --- |
| Voice or round over music (V-02) | music parked, restored paused when the voice queue ends | paused, never resumed | keeps playing, ducked to 5 % with 500 ms fades, restored | stopped and reset |
| Music over voice | voice replaced | voice paused, closed by a play command for music | both play, music ducked while the voice is active | voice stopped and reset |
| Same kind | replaced | replaced | replaced, the old one fades out 500 ms | stopped and reset |
| Recording over the app's playback (V-03) | paused and resumed after, by the host's setting (default on) | paused, not resumed; round may mix, by the setting | paused and resumed after (a deliberate deviation: the reference pauses nothing; a host can set it back) | paused, next and previous locked, resumed after |
| Something over a recording (V-07) | the recording goes on | stops into the preview | n/a | cannot happen |
| A second recording | refused | refused | refused | refused |
| Viewer video over message sound | paused; voice and music resume on close, round not | paused, not resumed | both slots paused, not resumed | paused, resumed on close if it was playing |
| System interruption, another app (V-04) | brief loss: pause and resume; lasting loss: pause | pause; nobody resumes, ever | not affected | a pause from outside, nothing resumes |
| Duck request from another app | go on at 0.2 | n/a | n/a | n/a |
| Short sound over playback | plays over | plays outside the session | voice and music ducked to 20 % for its length | plays over |

The iOS cell for **video sound** after an interruption is per preset
(resolution R16): a video-only host's preset keeps ADR 0004's "resume on
gained"; a preset with message sound, the chat's, is the reference's "nobody
resumes".

Fixed reference bugs are deliberate differences recorded in the feature
table (B-15 to B-18, B-52, B-57, B-92 among them): the app's own playback is
never recorded, a user's pause cancels an armed resume, a lost sound system
gets the whole setup applied again.

### Only the arbiter touches the platform

| Platform | What the hands own | Mapping from the active claims |
| --- | --- | --- |
| iOS | Category, mode, options, the active flag, the port override, the preferred input | One session configuration |
| Android | The focus request, the communication device | Per-player attributes plus one shared focus request |
| macOS, Windows, Linux | The output and input device choice | In-app arbitration only |
| Web | The cross-tab pause | The browser's rules |

Engines run with their own focus and interruption handling off. The native
side applies a decision on its own queue, off the main thread, and sends up
normalised system events. Activation can fail and is a normal outcome.

### Holding and rest on iOS

Holding and release are policy values with the iOS reference as the iOS
default (V-06): a paused player keeps its claim; release comes 1 s after the
last playing holder and at once after a recording or a call; nobody resumes
after an interruption. One deliberate difference: after release the arbiter
returns the session to a **resting state** the policy names (default
`ambient`), where the reference leaves the last category. A short sound
never deactivates the session, and every session call is off the main
thread.

### Routes and proximity

The output wish is part of a claim. Proximity (raise to listen, raise to
record) is an input the arbiter reads and turns into a route change for the
claims whose kind allows it (V-20). A headset going away is a system event
in the table: pause on the phones, reattach and go on at the desktop (V-32).

What was paused as the phone left the ear plays when it comes back where the
route policy says so (`SoundRoutePolicy.playsAtEar`: iOS). The arbiter lets the
claim go on and the player starts; what a recording, a phone call or another app
keeps paused stays so. Android leaves it to its user.

#### Built as: the phone at the ear

Built 2026-12-27: `RaiseDetector` (`PolicyRaiseDetector`) over the seam
`EarSensors` (`PlatformEarSensors`, whose native side only delivers readings),
`RaisePolicy` with a preset per platform, and `SoundRoutePolicy.raiseStarts` and
`earGain`. The arbiter owns the detector and tells it what the ear is for; a host
says which surface is in front and hears of a raise there.

| State | Trigger | Android | iOS | Desktop, web |
| --- | --- | --- | --- | --- |
| A voice or round plays, surface in front | near | Earpiece, once the phone was raised or is held upright; from the start again by the kind's rule | Earpiece, by the distance alone | Nothing is read |
| The same, no surface in front | near | Nothing is read | Earpiece | Nothing |
| It plays at the ear | away | Pauses, back to the loudspeaker; raised again it stays paused | Pauses; raised again it plays (`playsAtEar`) | n/a |
| It ends at the ear | end | The next thing starts (`onRaised`), recording at once | The same, recording after 1 s | n/a |
| Nothing sounds, surface in front | raised and near | `onRaised`, with raise to listen and raise to speak both on | The same; the distance is read only for 1 s after the motion | n/a |
| A raise started a recording | away | The arbiter ends it; `onLowered` for what has not started yet | The same | n/a |
| Headset on, a call, another kind sounds, a switch off | any | Nothing is read, the screen lock is given back | Nothing is read | n/a |
| Surface left, app hidden | leave | Nothing is read; what is at the ear stays there | Goes on while something plays | n/a |
| At the ear | screen | A proximity screen lock is held while the ear is watched; the system darkens it when near | The system does it by itself while the distance is watched | n/a |

- **The motion** is one pure rule, `RaiseMotionRule`: movement along gravity, six
  readings one way and then six the other, each above 15; ten weak ones at most
  between; good for a second. Upright at the ear counts as well. Table-tested
  over samples.
- **The motion on iOS is our own rule, not the reference's gesture class**, which
  is private API. Whether it is as sure on an iPhone is unverified.
- **What sounded at the ear for under half a second starts nothing by ending**
  (`startsAgainAfter`): a file that fails at once would be started for ever.
- **The host decides what to start**, in `onRaised`: resume a paused recording,
  else play the first voice nobody heard, else record after the given time.
- **The gain at the ear** is one value, 5 dB on iOS and 0 elsewhere. The reference
  has 12 dB for a start at the ear and 5 for a flip there while playing; one value
  was wanted, and the lower one distorts less. It is applied where the samples are
  ours (Ogg voices). AVPlayer goes no louder than the file, so an AAC voice and a
  round video get none.
- **The host declares `WAKE_LOCK`** on Android. Without it the screen stays on and
  the rest works.
- On Android the volume keys at the earpiece set the call's volume only when the
  host's activity says so (`setVolumeControlStream`): the window is the host's.

Checked on the Android phone (SM-S938B, 2026-12-27): 196 readings of each motion
sensor in 6 s, none after, the sensor unregistered; the screen lock taken and given
back, and gone with the process. It lay on a table: no raise and no dark screen
was seen. The simulator has neither sensor.

### Desktop devices

The desktop has no session to own; the hands there are the device layer:
one output and input device layer in `mpx_core`, through which short sounds
play mixed (ADR 0018) and which the audio engines and the recorder use
(ADR 0016, 0017), so no second device is opened.

### The web

Arbitration is in-page. The cross-tab hand pauses the app's other tabs when
one starts to play or record. Deliberate deviation from the web reference,
which lets tabs of different accounts play at once: any two tabs of the app
pause each other; the hand ignores the account. A start the browser refuses
comes back as the "activation failed" refusal.

### What a host sees

- The arbiter as a seam, with a fake in `testing.dart` and a contract suite
  the fake and every native side pass (Android, iOS, macOS, web, the desktop
  layer).
- The claim kinds, the table presets, a listenable "who sounds now", typed
  refusals.
- No permission and no declaration. The microphone and the background
  service types come with the recorder and the background player.
- A host that takes only video gets an arbiter with one kind and the
  behaviour ADR 0004 had.

### Built as: the core

In `mpx_core`, `src/sound`. The arbiter, the policies and the hands' seam
import nothing of Flutter and are tested under `dart test`.

| Part | Is |
| --- | --- |
| `SoundArbiter`, `SoundHandle` | The seam a participant sees: file, answer, dispose. A handle also tells where the claim is heard |
| `PolicySoundArbiter` | The arbiter over a `SoundPolicy` and a `SoundHands`; the host creates one per app |
| `SoundPolicy` | `SoundArbitrationPolicy` (the cells, the stance towards other apps, the cross-tab rule, dictation), `SoundHoldingPolicy`, `SoundRoutePolicy`, the switches' defaults |
| `SoundCell` | Beside, duck, enter ducked, pause (with what follows), stop, wait, refuse, or one of two by a host's switch |
| `SoundHands` | Apply a `SoundDecision` (hold or rest), report `SoundSignal`s |
| `SoundHoldersListenable` | "Who sounds now" for widgets; the arbiter itself has typed listeners, since foundation's listenable does not load without Flutter |

What the outline above left open:

- **An answer has two values**, `done` and `silent`. A holder also answers
  unasked when its user pauses or plays it: `silent` cancels an armed
  resume (B-17) and lifts the duck it causes. A holder left paused by a
  verdict files anew to sound, so it meets the table again (B-92).
- **Only a pause and a stop are waited for.** A duck displaces nobody: both
  sound while the fade runs. There is no timeout on an answer; a
  participant that goes away disposes its handle, which is an answer.
- **The desktop's music under a voice** needed a cell where the arriving one
  is the quiet one (enter ducked).
- **A waiting claim is no holder.** It is filed again when a claim leaves.
- **After the system took the sound** only a claim that wants to start asks
  for it again. A recording that merely goes on does not take it back, and a
  holder paused for good no longer keeps the platform. A grant to a new
  claim ends the events that had taken the sound.
- **The resting state is applied at start too**, when the policy names one:
  the first short sound may come before the first holder.
- **A refused resume** leaves the holder paused; it is not a refusal of its
  claim.

### Built as: the table and its presets

`SoundPolicies` holds one preset per platform and `videoOnly(platform)`, the
same preset with the video column of six rows replaced (R16). The whole
table, each cell with its source row and the inferred ones marked, is
chat_scroll_view `.scratch/audio/arbitration-table.md`; the test holds a copy
written by hand and one case per cell. Cells no reference shows follow two
rules: the app's own playback is never recorded (A-08, B-92), and a recording
is refused during a call.

**Dictation files a claim where the policy says so** (A-29).
`SoundArbitrationPolicy.dictation` is the kind it files as, or null. Android's
preset is null, as the reference: a dictation pauses nothing. The other
presets say voice recording. They have no reference to follow, and on iOS
only a claim may open the microphone. A host sets either value.

### Built as: the web's hand

`WebSoundHands`, over a small port (`SoundTabs`) whose browser fork holds the
API calls and nothing else. Run in Chrome only.

- **The tabs speak over a `BroadcastChannel`.** It reaches every tab, window
  and frame of the origin that opened the same name, never the sender, and
  needs no worker. The name is the app's, not the account's, so tabs of two
  accounts pause each other. Two apps on one origin name their own.
- **A tab tells of a start, not of a decision**: only when a kind sounds that
  did not. Telling on every decision would let a recording that goes on beside
  another tab's music pause it.
- **What came from another tab ends what this one had told**: a claim filed
  after it is a start again.
- **A refused start is known beforehand.** The hand touches no media element,
  so it cannot try one: it asks `navigator.getAutoplayPolicy` where the
  browser has it, else whether the page was ever touched
  (`navigator.userActivation.hasBeenActive`), and gives "activation failed".
  Chrome may let a page sound untouched, for a site its user plays on often or
  an installed app; there the hand refuses more than the browser would, and a
  host answers for itself (`mayStart`). A recording is not asked about: the
  browser puts its own question.
- Two tabs that start within the same moment pause each other both. Nothing
  breaks the tie; a user starts one at a time.

Three tabs of two accounts in Chrome 2026-12-26: each start paused the tab that
played, a recording was paused by nobody, an untouched tab was refused, and the
console stayed empty. Safari and Firefox were not run.

### Built as: the desktop's hand and its device layer

Provisional: no sound of it was heard on any system. `DesktopSoundHands` sits
over a seam, `SoundDeviceLayer`. Its library stays (ADR 0016).

- **Home.** `mpx_core`, in `native/device`, compiled by the core's build hook
  for Windows and Linux only. A phone's build gets no asset. macOS gets it only
  under a user define (`mpx_core: sound_device_layer: true`), which this repo
  sets so that a Mac runs its tests; on macOS and iOS the PCM path has an
  output of its own in `mpx_player` (ADR 0016).
- **Library.** miniaudio 0.11.26 (public domain or MIT-0), the candidate of the
  backends research, vendored unchanged by `native/device/tool/vendor.sh` and
  compiled without its encoders, graph and engine: WASAPI,
  DirectSound and WinMM; PulseAudio and ALSA; CoreAudio; and its silent
  devices for the tests. The system's libraries are opened at run time, so a
  Linux build needs no sound headers.
- **One output, mixed here.** 48 kHz stereo floats, up to 64 sources, each with
  a gain that fades by the frame. A source is a copied buffer (`play`) or a
  native pull function's address (`attach`), which is what an engine hands
  over. The device's thread never waits for another: a slot that is just coming
  or going is left out of one block.
- **Opened when needed.** While the arbiter holds the sound or a source sounds,
  and 500 ms beyond. A passing claim never reaches the hands, so a short sound
  opens the output by playing.
- **Opening, closing and listing run on the layer's own thread**, in the order
  asked. Events are posted to a Dart port, not called back: a port outlives its
  isolate without harm, which a hot restart needs.
- **Events.** Output lost (`SoundSystemEvent.outputGone` for the arbiter; the
  output reopens on the default device and the sources go on where they were),
  output moved (the system's default changed and the output followed), input
  lost (the recording ends; its recorder decides). A device id that is not there
  opens the default one.
- **Files.** `decode` reads a whole WAV, MP3 or FLAC file with the library's
  decoders, resampled to 48 kHz, on an isolate of its own; more than two
  channels are mixed down. It opens no device. It came with the samples of
  ADR 0018 and added 174 KB on macOS arm64 (169 to 343 KB); the sizes below are
  from before it, and Linux and Windows were not measured again.
- **The capture entry**: 48 kHz mono floats, one recording at a time, blocks as
  the device gives them.

What was run, 2026-12-26:

| | Library | Built | Run | Heard |
| --- | --- | --- | --- | --- |
| macOS arm64 | 169 KB | by the hook | contract suites over silent devices; the built-in output opened (140 ms) and played zeros | not heard |
| Linux arm64 | 199 KB | gcc and clang 18 in a container, not by the hook | a C program over silent devices, also under the thread, address and undefined-behaviour sanitizers; with no sound system every open fails cleanly | not heard |
| Linux x64 | - | by the `check` job, not run yet | - | not heard |
| Windows x64 | 208 KB (MinGW) | cross-compiled with MinGW, not MSVC | not run; the `core-windows` job builds it with MSVC, not run yet | not heard |

On the phones: the hook adds no asset (`device_layer_hook_test`), and an
Android AOT build of `PlatformSoundHands.forPlatform` holds none of the layer's
Dart code. On Linux that code is about 50 KB.

Opening a conferencing app's virtual device on the Mac blocked inside the
system's own call and never came back. The app stays responsive, but the layer
answers nothing more. So an open that takes longer than three seconds
(`SoundDeviceLayer.open(limit:)`), as long as the output of the PCM path has on
the Mac (ADR 0016), counts as failed: what waits for it ends unheard, a claim is
refused. A device that opens after all is closed again, unless it was asked for
once more. A layer whose device never comes back opens no other: each try waits
out the limit.

### Built as: the hand on iOS and macOS

`AppleSoundHands`, over a native hand in `mpx_core/darwin`
(`MpxSoundHand`, Swift, without the engine's types; the plugin's Objective-C
passes the channel `dev.mpx.sound` on to it).

**What to set is decided in Dart.** `AppleSoundSetup.of` is the pure mapping from a
decision to one setup; a host gives another function (`setupOf`). The native
side only applies.

| Decision | Category | Mode | Options | Loudspeaker by override |
| --- | --- | --- | --- | --- |
| Playback | playback | default | mixing or ducking, by the stance | no |
| Playback in the earpiece | play and record | default | A2DP; the stance | no |
| A recording | play and record | default | hands-free; the stance | when the output is "speaker unless a headset" and there is none |
| A call | play and record | voice chat | hands-free, A2DP, mixing | the same |
| Rest | ambient, solo ambient, or left as it is | default | none | no |

- **Every session call runs on the hand's queue**; the calls assert in a debug
  build that they are not on the main thread. The proximity sensor is the
  device's, not the session's, and is switched on the main thread as the
  platform demands.
- **A setup is compared with what the session says it has**, not with what was
  last asked, so a lost sound service, or anyone who changed it, is put right
  (B-52). An option changes under the active session.
- **Rest**: the outputs known to `MpxSoundOutputs` stop their engines, then the
  session is turned off, then the override and the preferred input are cleared
  and the resting category is set (B-47). Nothing is turned off at start.
- **Events are taken on the thread they come on**; only the hop to Dart uses the
  main thread. An interruption that ends without "should resume" is "lost for
  good", then the end. An end may never come: the sound given again is one.
- **A headset** that comes or goes while the sound is held has the override and
  the microphone applied again, as the override falls with a route change.
- **Another app's sound** is told by the system only to an app that is active
  and holds the sound. The hand reads it again with each decision and when the
  app comes back to the front, not in between.
- **macOS**: every decision is given. The output that goes away is seen in the
  system's device list, not the headphone jack of a Mac where built-in output
  and jack are one device. An app built with the device layer gets
  `DesktopSoundHands` instead.

**A reaction armed ahead** (`SoundReflexHands.arm`): "on this event pause these
outputs at once, then tell". The maintainer decided 2026-12-26 that a pause must
come through a stall of the UI isolate, so the arbiter arms it (below). On iOS the UI
isolate runs on the main thread, and the system posts an interruption on the
main thread too (its documentation), a route change on another. So through a
stall arming helps with a pulled headset only; an interruption is not even heard
before the stall ends, though the system silences the app itself. Main thread
blocked for 300 ms, 20 events each, 2026-12-26, debug builds: paused 0.05 ms after the event on
macOS (0.1 at worst), 0.09 to 0.15 ms on the simulator (0.2 to 0.9 at worst). A
call of `arm` takes 0.12 to 0.14 ms (median), 0.8 at the 95th percentile at most.

How it is used: an engine registers its output (`MpxSoundOutputs.add`) with a
pause that may run on any thread, and the handle carries the output's id
(`SoundHandle.outputId`). For each event the arbiter arms the outputs that sound
and whose cell says pause or stop, and arms again when that set changes; a cell
that lowers or lets go on arms nothing. The table stays in Dart: the hand holds
its last answers. An engine paused this way stands still and keeps its wish to
play, so its player does not take it for the user's pause; the verdict that
follows is the pause. Should the table say "go on" by then, the arbiter says it
again and the player starts its engine.

The video engines: AVPlayer is paused from the hand's thread. ExoPlayer takes
commands on the main thread only, so its audio output is paused on the playback
thread (`SilencedAudioSink`), whose clock the picture follows, and the player
itself once the main thread is free. A video on Android with no sound track
therefore stops only with the main thread. A player on Apple, main thread
blocked, was seen to stop on the simulator, a Mac and an Android phone (50 to
66 ms of the video armed, about a second unarmed, with a block of 800 ms).

**One that sets the session outside the arbiter.** A capture session changed the
app's category by itself for its microphone. With an arbiter it no longer does
(`mpxLeaveSoundToArbiter`); without one all is as before. **Then the microphone
needs a claim.** The round recorder has one through `RoundTakeRecorder`; the
camera session has none, so its videos may have no sound in an app with an
arbiter until whoever opens it files one.

The player pool sets no session: its players file claims (ADR 0004).

Run 2026-12-26 on the iPhone 17 Pro Max simulator (iOS 26.4.1) and a Mac: the contract
suite, the arbiter over the real session, a video of the pool under it; events and
the refused activation were made up. **Not checked on a real iPhone**: a call,
another app's sound, headsets and Bluetooth, the loudspeaker override, the
earpiece and its sensor, the silent switch, the background, a real reset, a
camera's microphone under a claim.

### Built as: the hand on Android

`AndroidSoundHands`, over a native hand in `mpx_core/android` (`MpxSoundHand`,
Kotlin, without Android's types; `MpxAndroidSound` makes the platform's calls).
Built from the platform's documentation, then run on one phone (below).

**What to set is decided in Dart**, as on iOS: `AndroidSoundSetup.of`,
replaceable with `setupOf`. A rest gives everything back.

| Decision | Focus | Usage | Device to talk through |
| --- | --- | --- | --- |
| Beside other apps | none is asked | media | the system's |
| Others quieter; pause; stop | transient may duck; transient; gain | media | the system's |
| Playback in the earpiece | by the stance | voice communication | the earpiece |
| A recording | by the stance | media | a headset with a microphone, when the input is the headset's |
| A call | by the stance | voice communication | the headset, else the earpiece or the loudspeaker |

- **One focus request** with one listener serves whatever sounds; a new
  decision replaces it. What stands and is still held is not asked for again.
- **Two threads.** Every call of the platform is made on the first. The focus,
  the noisy broadcast, the devices and the sensor are told on the second, where
  an armed pause runs, so neither the UI nor a slow call holds it up. Before
  Android 8 the focus is told on the main thread; the old call takes no other.
- **Events**: loss is "lost for good", a transient loss "lost briefly", may duck
  "duck request", each lasting one until the gain; `ACTION_AUDIO_BECOMING_NOISY`
  is "output gone" and is heard with or without the focus. The app is told to
  duck rather than turned down by the system (`setWillPauseWhenDucked`), so the
  table decides. A sound given again ends a loss, as no gain follows then.
- **A hand that does not answer** within ten seconds, on Android and on Apple's
  platforms, counts as a refusal and is reported (`SoundOp.handSilent`): the
  arbiter gives one decision at a time, and one that hangs would end every
  sound after it. The limit is on the channel, not in the arbiter: what a native
  hand still does is done before the next decision, which its queue holds, so
  the state stays true. The desktop's layer has a limit of its own (above).
- **Refused** is a request not granted at once; a delayed one is not accepted.
- **What the sound is taken for** goes to each output that asks for it
  (`MpxSoundOutputs.add`), since on Android the player's own usage decides
  where it is heard.
- **The earpiece** is reached by the usage and, from Android 12, by the
  communication device; the app's audio mode is not touched. Before Android 12
  the usage alone has to do. A Bluetooth headset's microphone is linked there
  only in an app that declares `MODIFY_AUDIO_SETTINGS`, which asks the user
  nothing; the package does not declare it.
- **The sensor** counts once it told two different values: some are stuck.
- **Not told**: another app's sound and a lost sound service, for which Android
  has no public notice that leaves out the app itself.
- **A phone call** is an "interruption", whether or not the app has the focus
  (`MpxPhoneCalls`), so nobody resumes after it and a recording ends into its
  preview. From Android 12 on it is known by the audio mode
  (`addOnModeChangedListener`: ringtone, in call, screening, redirect), before
  that by the telephony's call state; neither needs a permission there. The
  focus is lost briefly too, before or after, and the table settles both orders.
  Not seen: a call that rings without a sound, until it is taken, from Android 12
  on; a call that was on before the hand opened; calls of other apps, which are a
  brief loss like any app's sound (their mode, "in communication", is also that
  of the app's own calls).
- **A platform that throws** (too many receivers, a system service that died)
  refuses the decision at most. What the hand remembers is only what went
  through, so the next decision asks again, and the error is reported
  (`SoundOp.handFailed`). A sensor that throws refuses nothing.

Checked on the JVM (the hand over a made-up platform), in Dart and on a Samsung
SM-S938B (Android 16): the contract suite, a focus taken by a second request of
the app, a voice in the earpiece, an armed pause through a stall
([Measured](#measured)). **Not checked**: a refused focus on the device, a loss
to another app or a phone call, a pulled headset, Bluetooth, the sensor, another
phone or an older Android.

### Exit condition and fallback

The first issue of the arbiter's milestone measures on devices what a
prototype would have: iOS activation time per category and from which
thread; the switch from playback to play-and-record and back; the return to
the resting state 1 s after release; the round trip of a verdict against an
engine pausing natively; on Android the earpiece through a usage switch
against the communication device API, one shared focus request serving two
kinds, which volume slider moves a short sound, focus from the background
on Android 15; the latency of a short sample with the arbiter asked first.

| Decision resting on it | Exit condition | Fallback, seams unchanged |
| --- | --- | --- |
| The core in Dart | A verdict's round trip is not heard on an interruption or a pulled headset; iOS activation stays off the main thread | The pause on a system event moves to the native hand; the table stays in Dart |

The measuring code stays as the milestone's first tests.

### Measured

2026-12-26, two runs each, debug builds where not said: a Mac (macOS 26.6.1, built-in
speakers) and the iPhone 17 Pro Max simulator (iOS 26.4.1). An Android phone
has [its own table](#measured-on-an-android-phone). **Not checked on a real
iPhone. Not heard by anyone**: the output ran muted, and the times are the
output's own time stamps.

`SoundMeasurement` (`testing.dart`) runs the real arbiter over bare hands; the
native side and the commands are in the README of `mpx_player`'s example. The
events were made up: posted to the observer the system posts to on iOS, handed
to the same code on macOS, which ran under the iOS preset because the desktop's
pauses for no event. "Paused" is when the pause reached the player, in
milliseconds after the event was heard; a native pause is there at once.
Ranges are over both runs and both events (interruption, output gone), 40 of
each.

| The UI isolate | macOS: median | p95 | worst | iOS simulator: median | p95 | worst |
| --- | --- | --- | --- | --- | --- | --- |
| idle | 0.5 to 0.8 | 2.2 to 3.7 | 15.1 | 0.8 to 1.0 | 1.2 to 2.9 | 3.8 |
| 12 ms of work in every 16 | 4.6 to 5.2 | 11.6 to 12.5 | 12.6 | 2.9 to 5.8 | 11.2 to 12.3 | 20.8 |
| 48 ms in every 50 | 49 to 54 | 82 to 85 | 88 | 28 to 34 | 46 to 76 | 88 |
| one block of 300 ms | 262 to 266 | 288 to 290 | 293 | 263 to 264 | 288 to 290 | 291 |

A profile build on the Mac, two runs more: idle 0.2 to 0.3, 0.4 to 1.1 and
1.5 at worst; the busy rows as above, since the wait is the work's.

After a native pause what the output had already taken still sounds: 17 to
21 ms (median), 25 at most. After a verdict the same follows its pause.

**Verdict on the exit condition**

| Half | macOS | iOS simulator | Android | Real iPhone |
| --- | --- | --- | --- | --- |
| The round trip | Met while the UI isolate keeps up with its frames; not met through a stall | The same | The same through Dart; met through a stall by the armed pause | Open |
| Activation off the main thread | No session | Met | n/a | Open |

- The way through Dart costs about a millisecond, less than what the output
  still holds. Beside it stands only what the isolate is busy with: the pause
  waits for the rest of the running frame or block. No limit in milliseconds
  was agreed before the measurement, so "met" is a reading of these numbers;
  the ear has the last word.
- **A stall is the open risk**, and a pulled headset is where it would be
  heard: the sound moves to the speaker and goes on until the isolate is free.
  The armed pause removes exactly this case, with the table left in Dart. The
  maintainer chose it (R21), and it is built on Apple and Android.
- From its own queue, turning play and record on takes 189 to 194 ms and off
  70 to 142 ms (medians), and the main thread never stood still longer than
  10 ms. The same calls on the main thread stop it for 321 to 338 ms.

Also measured:

- **Mixing is switched under the active session**, without a deactivation:
  accepted and read back in 40 of 40 switches on the simulator. Whether
  another app's sound comes back without a deactivation was not to be seen:
  the simulator's apps do not notice each other's sound (a second app that
  took the session interrupted nobody).
- **Rest comes 1003 to 1004 ms after the last holder left** (median); the
  platform's calls for it take about 11 ms on the simulator. A sample asked
  for before it and one after it both sounded, 22 and 32 ms (median) after the
  call; the 10 ms more are the output starting again.
- **A sample does not pay for asking the arbiter**: 18 to 22 ms (median) from
  the call to its first frame, asked or not, at rest or beside music.
- The simulator does not tell the truth about the other categories: turning
  them on takes under 0.1 ms there, and a switch between playback and play and
  record left no hole in the tone. Both are open for a real iPhone.

#### Measured on an Android phone

2026-12-26, a Samsung SM-S938B (Android 16, API 36), its loudspeaker, muted. Two
runs of a profile build, 40 of each a run. The interruption is a real focus loss,
to a second request of the same app; the lost output is made up. Milliseconds
after the event was heard, over both runs and both events:

| The UI isolate | Verdict paused: median | p95 | worst | Last sound after it: median |
| --- | --- | --- | --- | --- |
| idle | 4.2 to 5.8 | 8.3 to 9.0 | 12.8 | 102 to 104 |
| 12 ms of work in every 16 | 9.1 to 9.8 | 15.4 to 16.2 | 17.2 | 108 to 110 |
| 48 ms in every 50 | 28 to 31 | 47 to 50 | 79 | 129 to 132 |
| one block of 300 ms | 263 to 266 | 286 to 289 | 291 | 358 to 362 |

A native pause reaches the player at once (0.1 at worst), and its last sound
leaves 96 to 101 ms later (median; 111 at worst): the output holds far more than
Apple's 17 to 21, and no pause of ours shortens that.

**The armed pause** (`AndroidSoundHands`, debug build, main thread blocked for
300 ms, two runs of 20 losses): 4.3 to 4.4 ms from asking for the focus elsewhere
to the pause (median), 7.9 at worst. A video under an 800 ms block played on for
50 and 66 ms armed, 990 and 1041 ms unarmed.

**The exit condition holds on this phone by these numbers**, with the armed
pause: a stall no longer delays it. Without it the condition fails through a
stall, as on Apple. A real pulled headset and the ear are open.

- **The earpiece is a matter of the usage.** Voice communication is heard there
  with nothing else asked; media stays at the loudspeaker even when the
  communication device is set to the earpiece and the system says yes. The hand
  sets both, so it stands. The way by the audio mode was not tried: the mode
  stayed normal, as the example lacks `MODIFY_AUDIO_SETTINGS`.
- **One focus request serves two kinds**: asked again for speech with the same
  listener it is granted, and the listener is told of no loss. A request takes
  0.3 to 0.5 ms, a loss is told after 0.5 to 0.8 (medians).
- **The volume slider** of a short sound (sonification) is the system's, of a
  notification its own, of media the media's, of voice communication the call's.
- **A sample** leaves 47 to 51 ms after the call (median, 75 to 81 at p95), the
  arbiter asked or not, at rest or beside music.

Focus from the background was not measured: somebody has to leave the app.

**Run again on the same phone the same evening**, after the packages above the
arbiter were built, two runs as before. Medians: a verdict pauses after 1.2 to 1.5 ms
idle, 3.3 to 5.1 with 12 ms of work in every 16, 24 to 26 with 48 in every 50, 264
to 265 under one block of 300; the last sound leaves 97 to 101 ms after a native
pause; a sample after 35 to 36 ms (59 to 64 at p95). Armed, under that block: 4.0 and
4.4 ms, 8.0 at worst; a video plays on for 54 and 57 ms armed, 917 and 998
unarmed. What a stall costs is as before. The idle pause and the sample are
quicker; why was not looked into, so neither number is a promise.

## Why

- One table gives one logic for six platforms, a fake without a device, and
  a host that can replace a cell. The clients differ in cells, not in shape.
- The core is the seam optional packages already meet at (ADR 0001), so the
  player, the recorder and the cue player reach the arbiter without a new
  edge.
- Typed claims let a kind that does not exist yet (a call) take its place
  without the arbiter knowing it.
- Waiting for the holder's answer keeps two sounds from overlapping while a
  pause is on its way down.
- Resting in `ambient` is what lets a short sound play on iOS when nothing
  of ours holds the session, without the cue player ever setting a category.

## Rejected

The tickets record no rejected alternative for the arbiter's model. What
they record as replaced: the pool as the audio owner (ADR 0004) and the
three session rules a cue-only design had (the arbiter owns the session
instead).

## Consequences

- Every mpx host links the session code. The cost is accepted: it is light
  and asks for no permission.
- `PlayerBackend.audioFocus`, `AudioFocus` and the session code of
  `mpx_player` are gone, their work is the hands'; "a new audible player
  pauses the previous" becomes cells of the table (ADR 0004 amendment).
- A host supplies the settings the table reads and may file a call claim.
- The iOS reference's two open points (the category never set back on
  release; a paused player keeping other apps silent) are answered by the
  resting state and by holding as a policy value. The feature table still
  lists them open (B-47, B-48).

## Unverified

On a real iPhone: activation time, a real interruption and a pulled headset,
what a switch to play and record does to the sound, another app's sound after
mixing is switched on. On Android: a pulled headset, a loss to another app or a
call, Bluetooth, focus from the background, a phone of another make. A start
Safari or Firefox refuses.

## Open in implementation

- The desktop's devices tell of no arrival: a chosen device that comes back is
  used at the next open, not at once, and a device list on show is read anew by
  its host.
- The quiet modes of Windows and Linux reach the notification policy through
  a host seam, not the arbiter (chat_scroll_view ADR 058 amendment).

## Provenance

Audio map (chat_scroll_view `.scratch/audio/`): decisions `08` (the audio
system), `09` (layers and packages), `13` (cues), `21` (the cross-tab
deviation), `23` (exit condition), `24` (resolutions R3 and R16); the feature
table `table.md` (rows A, V-01 to V-07, V-20, V-32); research `01` to `06`,
`17`.

## Related

ADR 0001 (topology), 0004 (the player), 0016 (audio playback), 0017 (voice
recording), 0018 (cues and haptics).
