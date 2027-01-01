# ADR 0017: Voice recording

`mpx_capture` records voice. A **voice recorder** seam sits beside the round
recorder and follows its shape; under it a platform gives only a **PCM
capture hand**, and one Ogg/Opus codec encodes on every platform, behind a
**codec seam** in `mpx_core` implemented by a package with a build hook
(`mpx_opus`). Above the recorders one headless **record
session** per app runs the whole gesture for voice and round alike (intents
in, a sealed phase out), fed by a pure **record gesture policy** that turns
raw pointer and key events into intents. The session's contract and the
gesture policy are pure Dart in `mpx_core`; `mpx_capture` implements the
session, so a UI package draws a record control without linking the
recorder. A paused recording is a **recorded
take** the host keeps under an owner key. The send seam knows a **growing
output**, a file that is still being written; no recorder produces one yet.
None of it says "message" or "chat".

**Status**: Proposed (2026-12-26; decided with the maintainer in the audio
map, 2026-12-25; built, see the "Built as" sections)
**Relates to**: 0001 (amended: the codec package and seam, the record
session's contract in the core), 0007 (amended: the voice recorder, the
record session's implementation, the microphone alone; its rejection of
upload while recording stands), 0012 (growing upload sources), 0015 (the
microphone's claims), 0016 (the PCM path decodes through the same codec)

## Context

`mpx_capture` records round video and has no voice recorder. All four
reference clients record voice as 48 kHz mono Opus in Ogg, 20 ms frames, at
30720 or 32000 bit/s, with a waveform of 100 five-bit peaks. Apple's
frameworks neither play nor write Ogg/Opus, so one bundled encoder and
decoder is needed anyway. The record control's behaviour (hold, slide to
cancel, slide to lock, pause, preview, trim, send) is a full state machine
on every client, with different thresholds and a different gesture per
input class; both mobile clients upload a round video while it records.

## Decision

### Layers of the gesture

| Layer | Takes | Gives | Where |
| --- | --- | --- | --- |
| Record session | Intents: start, lock, pause, resume, stop to preview, send, cancel, switch kind, trim, set view once, play / pause / seek the preview | A sealed phase (idle, starting, recording held, recording locked, paused, preview, finishing, refused) with the take's time, level and waveform | Contract in `mpx_core`; implementation in `mpx_capture` |
| Record gesture policy (pure) | Raw pointer and key events (down, moved by dx / dy, up with a velocity, cancelled, key), the input class, the session's phase | Intents, and progress toward cancel and toward lock for a skin to draw | `mpx_core`, beside the session's contract |
| Record control | Pointer events, the session's phase | Pixels | The host's (the chat's is in its own UI package), over the contract only |

- The gesture policy is one table per platform and input class: hold and
  slide on touch, hold or click with a mouse, keys, click to start and click
  to send on the web. It holds the reference's thresholds (V-08, V-09), the
  second press guard and the tap hint. It is tested as a table without
  widgets; a host with its own control gets the same rules.
- As built: a value (`RecordGesturePolicy`) with one pure function, state and
  event in, state and intents out. It owns no timer: the state says when it
  wants to hear of time. The web's preset is one click form for every width
  and input class; a narrow window can have rules of its own. A release while
  the session still starts is sent like any other, and the session drops it
  as too short.
- The session's guards (minimum length, busy while starting or finishing, a
  stop during a finishing send, permission answered mid-press) are rows of
  its own state × trigger × platform table.
- What a verdict of the arbiter does (a call, a lost focus, a route change)
  is a row of the same table (V-07).

### The contract in the core

| Part | Holds | Where |
| --- | --- | --- |
| Contract, pure Dart | The session's interface (intents), the sealed phase, cue events, the recorded take, the take store and send seams with the growing output shape, "may start", "may send", "stop and wait for a decision", the record gesture policy, the camera picture as a texture handle; one fake and one contract suite each | `mpx_core` |
| Implementation and hands | The state machine with its table, the PCM capture hand, the voice recorder, the round recorder, the processor slot | `mpx_capture` |
| Binding | A host that records constructs the implementation and gives it out as the contract's type | The host |

- A package that draws a record control depends on `mpx_core` only. A host
  that records adds `mpx_capture` and binds it; a host that gives no session
  has no record control and links no camera or microphone code.
- The same shape as the codec: a seam in the core, an optional package
  behind it, the host joining the two.
- The session emits its own cue events and names no sound: a host's record
  control maps them to its cue layer's moments.
- The camera's picture, and the round preview's, are in the phase as a
  texture handle a skin paints. The preview widgets of `mpx_capture` stay
  for a host with its own UI over the recorder.

### Built as: the contract

In `mpx_core`, `src/recording`. It uses foundation's `ValueListenable`, as
the rest of the package does; it has no channel and no permission.

| Part | Is |
| --- | --- |
| `RecordSession` | The ten intents, and `restore` / `leave` for an owner that comes and goes; `phase`, `cues`, `skin` |
| `RecordPhase` | Eight sealed phases. Held, locked and paused carry a `LiveRecording` (owner, kind, elapsed, level, waveform, view once, picture); preview carries the `RecordedTake`, how it may be cut (`trimRules`) and how it is heard (`playback`) |
| `RecordRefusal` | The arbiter's `SoundRefusal`, or a permission, the host's no, a failure |
| `RecordTakeStore`, `RecordSender`, `GrowingOutput` | The host's seams |
| `RecordRules` | "May start", "may send" (yes, no, or stop and wait for a decision), "offers view once" |
| `RecordCue` | What happened, with no sound's name |

- **Refused is passed through.** The session goes on in the same turn, to
  idle after a start, so a failed start ends in idle (B-93) and no build draws
  a refusal. A control hears it as a listener or as a cue.
- **Paused and preview differ**: a paused recording is still open; a preview
  is a take that can be heard and cut. Both can be recorded on, locked.
- **A sender gets a cut file.** The trim is a range only while the take is in
  its preview or in the store.
- **A take the host does not take** goes back to its preview.

**The camera picture is a value**, `RecordPicture`: a texture id, the size of
the frames as the texture holds them, quarter turns, mirrored, still (the
camera changes or comes back from a pause), and the interface's shape the
turns are for. A camera session's value maps to it field by field; the round
recorder fills the first two. A skin paints it with `Texture` alone. The
recorded picture of a round's preview has the same type.

**Which answers a skin reads, and which the host passes:**

| Answer | From | Why |
| --- | --- | --- |
| A player bar shows the preview (V-16) | `RecordSession.skin` | A platform's rule; a control and a bar must agree |
| Which hints there are and how often (V-55) | `RecordSession.skin`, a preset per platform in `RecordSkinPolicies` | A platform's rule. The host counts how often each was shown, and words them |
| View once is offered (V-17) | The host, through `RecordRules`; a skin reads it from the phase | It depends on whom the owner key stands for |

### One session, the host keeps the take

| Area | Decision |
| --- | --- |
| Scope | One record session per app, like the arbiter and the shared player; a screen only shows it |
| Owner key | The session is started with an opaque owner key the host gives. mpx knows no chats |
| Leaving, backgrounding, losing the sound | The platform's policy (V-10) either asks to discard, or pauses and hands a **recorded take** (file, duration, waveform, trim, kind, view once) to a **take store** seam under that key |
| Return | The session lifts the take back into the preview and can record on |
| Restart | Whether a take survives a restart is a policy value |
| What the session knows of sending | Only "may start", "may send" and "stop and wait for a decision". Paid, scheduled and silent sends and slow mode are the host's |

### Capture

| Area | Decision |
| --- | --- |
| Recorder seam | The voice recorder sits beside the round recorder and follows its shape: permission, start with a config, a recording with pause, resume and stop, a job |
| Platform part | A PCM capture hand only: 48 kHz mono blocks, the device list and choice, device lost |
| Encoder | The codec package's, on every platform, Android too: one encoder makes one kind of file, and the system's is missing on older Androids. Not measured against the system's |
| Output | Ogg/Opus, 20 ms frames, bitrate from policy (V-13) |
| Level | One scale, 0 to 1, computed in Dart from the blocks |
| Waveform | Computed live: a running peak per bucket, folded to 100, written as clean 5-bit peaks in the wire form the clients share |
| Pause and resume | Append to the same file |
| Trim | A packet copy everywhere, never a re-encode |
| Permission | The microphone has its own request, apart from the camera |
| Claims | Its own claims with the arbiter (voice recording, round recording), beside the camera's claim |
| Processing | The capture pipeline keeps a place for a processor; noise suppression is not built |

### Built as: the voice recorder

In `mpx_capture`, `src/voice`.

| Part | Is |
| --- | --- |
| `PcmCaptureHand` | The microphone's access and its request, the device list, `open(input)` giving a feed of 48 kHz mono blocks. A device that is gone is replaced by the default one; a lost one ends the feed with `deviceLost` |
| `VoiceRecorder` | Access, devices, `start` giving a `VoiceRecording`: `started`, `state`, `waveform`, `output`, and pause, resume, stop, cancel |
| `CodecVoiceRecorder` | The one implementation, in Dart, over the hand, the codec seam and the arbiter |
| `VoiceRecordPolicy` | Encoder (V-13), the delay before the microphone opens, the silent head and the fades (V-14), the level's scale; a preset per platform |
| `PcmProcessor` | The slot between the microphone and the encoder. One that throws is dropped |

- **A recording is there at once**, unlike the round recorder's, which comes
  once frames flow: a press can end before the microphone opens, and the
  recording under it has to be cancelled, or the next press is refused as
  "microphone taken". It has its own output: a `CaptureJob`'s has the size of
  a picture.
- **The claim lives as long as the microphone is open.** A pause closes the
  microphone and gives the claim up; a resume files it again and may be
  refused, which leaves the recording paused. A verdict that takes the sound
  is a pause with a reason; it is answered once the device is free.
- **Which microphone (V-19)** is the sound policy's `inputOf`, not a second
  rule here.
- **Recording on after a take** writes a new file: the kept packets of the
  old one, joined with the new ones at the end. The old file is left alone.
- **The waveform** is computed from what is encoded. A finished file is not
  read again for it; measured through the real codec, a few of the
  100 peaks were one step off.
- **Pages are one second** on every platform, as the codec package settled.

### Built as: the record session

`CaptureRecordSession` in `mpx_capture`, `src/record`, with every platform
answer in one value, `RecordSessionPolicy`. What building it settled, in the
contract:

- **Leaving has two forms.** `leave(owner)` may answer "ask to discard" or "ask
  to pause" (iOS) and then changes nothing. `leave(owner, mayAsk: false)` is
  for a screen that is gone already: the take is kept, or thrown away where the
  platform keeps none.
- **A refused resume loses nothing**: refused is followed by the pause or the
  preview it came from, not by idle.
- **A stop while it starts is a take that was too short** (B-62): idle at once.
- **A stop is paused until the file is finished**, so send, cancel and resume
  asked in between are taken, not lost.
- **Resuming is locked at once**; a pause before the microphone is open takes
  it back.

And in the implementation:

- Where takes are kept, the store has the take from the moment there is a
  preview, not only on leaving: an app killed in the background loses nothing.
- What goes on from a take is never too short, and if it breaks down that take
  is still there.
- The app's lifecycle comes in through `PlaybackLifecycleSource`. The sound of
  a raised start is a hook of the host's that the recorder waits for once it
  has the sound; the cue `raised` follows it, when recording begins.
- The longest take on a desktop: held is sent, locked ends into the preview.
- A trimmed take is cut into a new file by `VoiceRecorder.cut`, packets copied.
- A round video is refused (`failed`) where no recorder for it is bound.

### Built as: a round under the session

`RoundTakeRecorder` in `mpx_capture`, `src/round`, binds the round recorder
to the arbiter. The session drives a voice and a round
through one internal shape and keeps one table.

- **The claim** (round recording) is filed before the camera opens and given up
  once it is closed. A paused round keeps it: its microphone stays open. The
  camera's own claim is the recorder's, as before; a camera taken away loses
  the round, since the recorder drops the file.
- **Limits and encoding (V-12)** are `RoundRecordPolicy`, a part of
  `RecordSessionPolicy`. Its `offersGrowingOutput` is off in every preset and
  without effect until a writer exists.
- **At the longest** every preset ends into the preview. Android's said "sent"
  until 2026-12-26: a misreading of its reference, whose timer stops the round
  into the preview. `RecordAtLongest.send` stays for a host that wants it.
  `RecordSession.longestOf` tells a control the length, also in idle; it is the
  recorder's own limit where that is shorter.
- **The camera's buttons.** The contract has `switchCamera` and `setFlash`, and
  the recording phases carry a `RecordCamera`: can switch, is switching, has a
  light, light on, the screen is the light, comes nearer. A change is taken one at a time, stands the picture still and
  goes on in the same file; the light is out after a pause and the end, and
  after a change except on iOS, where the other camera's goes on.
  What is offered is `RoundRecordPolicy.switchesCamera`, `lightsScreen`,
  `lightsTorch` and `zoom`, on for the phones, off for the desktop and the web.
- **The first camera** (2026-12-27). Android's reference opens the front camera
  the first time ever and from then on the one that recorded last: one value for
  the app, kept in its settings over restarts, written whenever a camera is
  active. iOS always opens the front one. The desktop and the web open the device
  chosen in the settings for calls, which has no side here; ours open the first.
  `RoundRecordPolicy.remembersCamera` and the host's `RoundCameraMemory`. Where
  the camera kept is not there ours takes the other; the reference fails.
- **The change of the camera** (2026-12-27). On Android both cameras are bound at
  the start where the device names them as a pair that works together (API 30 on,
  under 60 frames a second, no Exynos chip: two open cameras bring its kernel
  down); the other one's frames are taken and dropped until it is asked for, and a
  change is a cut. Elsewhere, and when an open camera stays silent for 2 s, the
  other one is opened alone: the file gets frames all the while (the last picture
  under a growing blur, paced by how long the last eight changes took), then the
  new picture mixed in and cleared up within 210 to 300 ms. The preview keeps the
  last frame; covering it is the skin's. On iOS and macOS the session is
  reconfigured and the new picture fades in over 200 ms; two cameras at once
  there are not built. The first zoom closes the other camera: some devices break
  down over a zoom with two open. The change answers at the first new frame.
- **The start says how far it is.** `RecordPhase.starting` has a `step`
  (checking, asking, opening) and a `camera`. Fields and not phases of their
  own, so that no exhaustive switch over the phases breaks and a skin that needs
  neither changes nothing. "Asking" is told only where the platform is known to
  put a question; where it is not known the start stays at checking until the
  answer. The camera is described as soon as the recorder has listed the
  device's (`RoundVideoRecorder.listCameras`), which nothing waits for: the first
  look took 0.26 and 0.39 s on a Mac, later ones under 30 ms. A device with one camera
  thus offers no change from the start on. Its buttons do nothing before the
  round records.

  | Before the camera is open | A question is due | The cameras |
  | --- | --- | --- |
  | Android | Known, from both permissions. One refused for good in an earlier run of the app looks open: the system then answers by itself, and asking lasts for a moment | From the camera service, without access; an external one is not counted, as the recorder opens none |
  | iOS, macOS | Known, from the authorization of both | Listed without access; on a Mac the first is the front one, a second the back one |
  | The web | The microphone's, where the browser's permission query answers; elsewhere open until the page was once let in | No round recorder: absent |
  | Windows, Linux | No question exists | No round recorder: absent |
- **A finished round cannot be recorded on.** The recorder writes one whole file
  and nothing here joins two. The preview says so (`canRecordOn`), a resume is
  ignored there, and a skin offers none. A paused round goes on in its file. The
  reference clients go on from a round's preview: that waits for the later
  writer.
- **The pictures.** The camera's is in the phase from the first frame until the
  take is there. The recorded one is the preview player's (see Preview), open
  for as long as the take is in the preview.
- **A trimmed round** is cut by the `Transcoder` the host binds; without one a
  round is not offered a trim. A cut that moves the start encodes again. The
  phones offer it, the desktop and the web do not (R-51).
- **Permission.** The round recorder says beforehand whether it would ask
  (`wouldAsk`), for the camera as for the microphone. "Press again after the
  prompt" holds after either question; before, only where the microphone was
  undecided.

### Preview

The paused take plays through its own small player that files the "recorded
preview" claim, outside the queue (V-16). Whether a player bar shows it is a
policy value. A skin reaches it through the contract only: its play state
and position are in the phase, its play, pause and seek are asked of the
session.

As built (issue 42):

- **Where the player lives.** Three parts, and no edge between the optional
  packages. `mpx_core` has the seam `RecordPreviewEngine`: it opens the file of
  a take, plays, seeks, fades, and gives a round's picture. `mpx_capture` has
  `RecordPreviewPlayer`, which files the claim and holds the rules, over
  whatever engine the host binds. `mpx_player` implements the seam with
  `PlayerRecordPreviewEngine`: one platform player per take, outside its pool,
  so that it takes no slot, no queue and no audio focus. The one seam replaces
  the earlier one for a round's picture: one decoder gives sound and picture.
- **How a skin reaches it.** `RecordPhase$Preview.playback` is the wish to play,
  the position in the whole take and the reason of the last refusal.
  `RecordSession.playPreview`, `pausePreview` and `seekPreview` drive it. A
  null `playback` says that nothing can play the take. A refusal stands in the
  preview until the next play; the phase does not turn refused and no cue is
  told, since no recording was refused.
- **The claim** is filed with the first play and kept through a pause of the
  user's, which answers it "silent". It is given up at the end of the kept part,
  and when the preview ends, only once the player is closed: the microphone of a
  recording that goes on waits for that. The file of the take is deleted after
  it too.
- **Trim (V-15).** `RecordTrimRules` says from which length a take is cut and
  how short a part may be: 1 s on the phones, 200 ms on the desktop; iOS from
  2 s on; the web cuts nothing. A range too short is widened away from the
  handle that stayed. Part of the limit is a width, which a skin asks of
  `shortestIn`. The phase carries the rules where a cut is offered, so a skin
  draws no handle that does nothing.
- **A finger** on a handle or on the waveform sends its moves as not `settled`:
  the preview stands still and nothing is stored. Let go, a seek goes on if it
  played; a handle does what `RecordPreviewPolicy.release` says (Android plays
  on if it played, iOS always plays and after the second handle only the last
  second, the desktop stops).
- Going on after a cut drops what was cut off. `RecordHint.trim` is the skin's
  question before it, once on Android and iOS (R-56).
- **Not modelled:** the silent loop in which the reference clients show a round
  before it is played. Its picture stands still until the play.

### Voice and round

| Shared | Apart |
| --- | --- |
| The session, the gesture policy, the lock, the take store, the send seam, the control's frame | The recorders, the limits (V-11, V-12), the preview surface |

Switching kind is an intent, allowed only in idle; the kind is remembered
through the host's store.

### The growing output: the seam now, the writer later

| Area | Decision |
| --- | --- |
| The shape | The send seam and the session know a growing output: "written up to byte N", then "finished" |
| The round recorder | Unchanged. It writes a plain file, rewrites its head at the end and reports only "finished". ADR 0007's rejection of upload while recording stands |
| A writer that can be read while it grows | Later work on Android and Apple with its own amendment, switched on by policy. Until then the session offers every take when it is finished |
| The early upload | The host sender's, once a writer exists. A trim or a cancel after the start discards what was uploaded |
| Tests | The growing shape is covered by the fake send seam and its contract suite only |

Both mobile reference clients upload a round while it records; the policy
value that would switch it on (the phones) is kept, off until the writer
exists.

### The capture hands of Windows, Linux and the web

- **Windows and Linux** record through the arbiter's `SoundDeviceLayer`
  (`SoundDeviceCaptureHand`), so that the app has one input open. The arbiter
  chose the device already, from the same settings: the input given to `open`
  changes nothing. These systems ask no one, so access is always granted; a
  microphone turned off in the system's settings does not open or is silent.
- **The web** (`WebCaptureHand`): `getUserMedia` into an audio worklet that
  posts 20 ms blocks to the page, which hands them to the codec's worker. The
  page touches a block twice and encodes nothing. The blocks go through the page
  since the recorder needs them there: the level, the waveform and what a
  recogniser hears.
- The worklet is an asset of the package, like the codec's worker, so that a
  content security policy needs no exception. `worklet:` is a host's own place.
- The context runs at 48000. A browser that joins no two rates gets a context of
  the device's rate, and the worklet makes up the difference between samples
  (linear).
- A browser may go on saying that it would ask after it was answered; the hand
  remembers a yes, and a later no of the browser's wins.
- A context that stops running (a call, a page put to sleep) is a lost device:
  the recorder pauses and loses nothing.

### The capture hands of Android, iOS and macOS

`PlatformCaptureHand` over the package's native side: a microphone per opening,
on a thread or queue of its own, so that a device that does not answer holds up
neither the app nor the next opening. An opening fails after 3 s.

| | Android | iOS | macOS |
| --- | --- | --- | --- |
| Reads | `AudioRecord`, 48 kHz, 16 bits | An input unit of our own | The same, on the device's rate, brought to 48 kHz |
| Which microphone | The system's. A device asked for by id is asked of this recording alone. For the headset, the input of the communication device the arbiter set | The session's, which the arbiter set; the input given to `open` changes nothing | The default one, or the one with the uid |
| Lost | A read that fails; the device in use is removed | The sound service is reset; the port in use is gone from the inputs; the unit stands still for half a second | The device is not alive any more; the unit stands still |
| Asks | Through the plugin's activity; "denied" once refused with no further question to come | The system's question | The same |

- **It sets nothing of the app's sound**: no category, no activation, no focus, no
  communication device, no preferred input. A test reads the native sources for
  such calls. It does read the session (inputs, route) and the communication
  device.
- **A lost microphone is lost also where the system goes on with another.** The
  phones do that by themselves. The recorder pauses, and the user goes on or not,
  the same on every platform.
- **A unit that stands still is looked at again after half a second**: a call
  stops it too, and that is the arbiter's to tell. By then its verdict has closed
  the microphone.
- **A system unit, not `AVAudioEngine` or a capture session**: the last sound
  before a pause is some milliseconds old and not a tenth of a second, and
  neither touches the session behind the arbiter's back. It is the choice of the
  PCM path for its output too (0016).
- **A Mac built with the device layer has this hand too**: the layer cannot ask
  for access.
- **The encoder is the bundled one on every version of Android** (C11), so
  nothing here depends on the API level.
- `isSilent` gives silence in the time of a microphone through the same queue,
  channel and events. It stands in where nobody may be asked.

### Dictation

Three more phases and intents of the same session behind the host's
recogniser seam (V-56), on by policy on every platform. Without the seam the
gesture and its buttons are not shown.

Built as follows; the table with every state is chat_scroll_view
`.scratch/audio/record-gesture-table.md`, S-90 to S-133 and G-90 to G-114.
**Amended by ADR 0020**: the recogniser, the switches, where the sound is
tapped and how a text ends. The rows here say what holds now.

| Area | Decision |
| --- | --- |
| Phases | `dictatingHeld`, `dictatingLocked`, `dictationPaused`, each with a `LiveDictation` (the recogniser's `LiveSpeech`, time, level). Starting and finishing are the session's own |
| Intents | `dictate`, `keepText`, `sendText`, `skipLastWords`, `pickLanguage`. Lock, pause, resume and cancel serve both. `RecordIntent.pause` is new for the gesture's pause button |
| The entry | `RecordSpeech`, a value the host gives the session: `RecordRecogniser` (ADR 0020), `RecordTextSink` (into the field, or sent), `accessFor` (not at all, beside a voice, instead of a voice) the user's setting for the live transcript, and the languages that are likely |
| `SpokenText` | Words with their times, so that a trim drops those outside it. A recogniser without word times gives one piece |
| What is offered | `RecordSession.dictationFor`: none, slide or hold. A control hands it to the gesture policy (`RecordGestureContext.dictation`). Without the entry it is none and `dictate` is false |
| Switches | `RecordSpeechPolicy` in `RecordSessionPolicy.speech`: on everywhere but for the slide, with what differs by platform in ADR 0020. Where a host turns the slide on, it is off while voices are written down |
| The slide | `RecordDictationAim`, a value of the slide rules, in Android's preset only |
| The sound of a dictation | `DictationRecorder` in `mpx_capture`: the PCM hand, 48 kHz, no file. A host's recogniser resamples. The claim is `SoundArbitrationPolicy.dictation`, read at each opening; null files none |
| The sound of a transcript | A tap of the voice recorder (`onSound`): the samples as they were heard, before the file's beginning and end are shaped. No second microphone or claim. The recogniser has it from the start and is asked at the lock |
| The end | Finishing until the recogniser's last words, however late a model loads, then the text goes to the sink. The person can skip the wait or leave it (ADR 0020). What was said is lost by a cancel only, and on the desktop by leaving |
| A take | `RecordedTake.transcript`, which the host's store keeps with a draft. A sent take has none: no message carries one |

The transcription seam of the chat's content model takes a finished item. It
is not this one: a host bridges both to one recogniser.

### The codec

| Area | Decision |
| --- | --- |
| Seam | In `mpx_core`: `OggOpusCodec`, over samples and a file's bytes. The live waveform (`AudioWaveformBuilder`) and the 5-bit wire form (`AudioWaveformCodec`) are pure Dart beside it, the same for every implementation. The host hands the implementation to the recorder and to the player in its composition root, as it hands decoders today |
| Package | `mpx_opus`: a build hook over libopus 1.6.1, libogg 1.3.6 and opusfile 0.12; a WASM build for the web. The sources are in the package, unchanged, and compiled in the host's build: about ten seconds, no prebuilts to release |
| Reading | opusfile demuxes and seeks: it finds the exact sample, reads files of several streams and survives damage, which a demuxer of our own would have to earn |
| Build | One configuration everywhere: float, plain C, no per-processor code. A minute of sound takes about 170 ms to encode and 50 ms to decode on an M-series Mac |
| Paging | A page holds one second of sound, and a pause ends it early (`OggOpusSettings.pageDuration`, `OggOpusEncoder.flush`). See below |
| Does | Ogg/Opus encode and decode, the waveform from PCM and from a file, crop and join |
| Web | The WASM build encodes every recording, fed by an `AudioWorklet` (the backends research's recommendation), and decodes Ogg where the browser cannot |
| Files | A file we write is clean. A file another client wrote badly (a waveform with planted zeros) is read and drawn as it came |
| Conformance | Golden files both ways: files the four reference clients wrote decode with the expected duration and waveform; files we write are checked for page layout, granule positions and tags, and are played once in each reference client on the device checklist |

### The web's build

| | Choice | Why |
| --- | --- | --- |
| Compiler | The WASI SDK, one version pinned by hash (`native/tool/build_web.sh`) | It makes a bare module with no script of its own; its output is the same on every host, so a check can compare bytes |
| Where the file is | In the package, as an asset for the web alone | A Flutter web build runs no build hook |
| Who builds it | The workflow *Opus for the web*. It fails when the committed file is not what the sources give, and its artifact is the file to commit | Nobody has to trust a binary somebody made |
| Off the page's thread | One worker for the page, started at the first call and kept. Calls are served in order, bytes and sound are transferred | Several files are open at once in one library; a second recording does not load it again |
| When it fails | The worker is ended, what was open fails with `OggOpusFailed.codec`, the next call starts another | A page that was offline can record later |
| A host's own place for the files | `LibopusWebFiles` | A content security policy or a CDN is the host's |

### Crop and join

The editor in `mpx_opus` takes packets through opusfile, the reader the decoder
uses, with a callback in the decoder's place: a cut is at the sample the decoder
would seek to, and what opusfile reads (streams end to end, a time that does not
begin at zero, damage) can be cut.

| | A crop | A join |
| --- | --- | --- |
| Where it falls | On the sample: the pre-skip and the last granule position say where the sound begins and ends | Between packets, so up to two packets (40 ms) of what a file's own ends hide are heard |
| Before the sound | 80 ms of packets a decoder has to hear, skipped by a player | Nothing: the packets before the first sample heard are left out |
| Streams | A file of several keeps them, each exact | One, under the head and the tags of the first file |
| A stretch that is missing | Stays missing, in its place: a new page begins with a later granule position | The same |

- **A crop hides sound.** The 80 ms before the cut and the rest of the last
  packet are in the file, not played, and anyone who opens the file can get at
  them. Leaving the 80 ms out would make the first moments wrong.
- The first moments of a crop differ from the uncropped sound as they do after
  any seek in it: by up to about 0.06 of full scale in the first 200 ms of the
  sounds measured, under 0.005 after. What a crop gives and what a seek to its
  start gives are the same to the bit.
- A page holds a second, as where we write.
- An hour is cut in about 40 ms on an M-series Mac.
- Conformance runs on our own files so far (`test/files/written`), written and
  read. Files other applications recorded are put into `test/files/reference`
  with a sidecar and are read by the same check.

### Paging

One reference writes a page for every 20 ms packet, the others one a second.
We write one a second on every platform.

| | A page a packet | A page a second |
| --- | --- | --- |
| Cost at 30720 bit/s | 28 bytes a packet of about 77: 36 % more to send | 77 bytes a second: 2 % |
| The file while it grows | Complete to the last packet | Up to a second behind; `flush` ends the page where the file is read, at a pause |
| A crash while recording | Loses under 40 ms | Loses up to a second |

- What needs a complete file is a pause, a preview and a take handed over, and
  each of them is a moment the recorder knows: it flushes there. The bytes are
  paid on every voice message sent.
- Reading does not depend on it: a seek lands on its sample either way.
- The length is a setting, so a host that uploads while it records can take a
  shorter page.

## Why

- With the codec apart, a platform's recorder shrinks to a capture hand, and
  one encoder gives the same files and the same waveform on every platform.
- A gesture policy apart from the session makes every threshold a table
  test and serves a host that draws its own control.
- An app-wide session with an owner key lets a recording outlive its screen
  without mpx knowing what the screen was.
- With the contract in the core a UI package draws the control and tests it
  on the fake with no edge to the capture plugin, so "a host without
  recording links no camera or microphone code" holds for a host of that UI
  package too, not only for a host of a composer.
- Knowing the growing output at the seam now lets a later writer switch the
  early upload on without changing the session, the send seam or a host,
  and without putting an uploader in the recorder.

## Rejected

The tickets record no rejected alternative for the recorder. Two placements
were reversed:

| Alternative | Why not |
| --- | --- |
| The record control in the composer's package | The composer would know recording. Reversed while deciding: the control is the host's UI |
| The session whole in `mpx_capture`, a UI package depending on it (the handoff's R10) | Every host of that UI package would link the camera and microphone plugin, recording or not. Corrected after the handoff (R19): the contract is in the core, the implementation stays in `mpx_capture` |

## Consequences

- `mpx_core` gains the record session's contract, the gesture policy, the
  take store and send seams and their fakes, all pure Dart: no permission,
  no native code.
- `mpx_capture` gains the voice recorder and the record session's
  implementation, and platforms it does not record on today (Windows, Linux,
  the web for voice).
- A UI package that draws a record control takes `mpx_core` only; the host
  that records adds `mpx_capture` and `mpx_opus` and binds them.
- A host that wants a voice recorder under its own UI takes `mpx_core`,
  `mpx_capture` and `mpx_opus`.
- The microphone string and the Android microphone service type come with
  the recorder; the host declares them.
- Trim by packet copy differs from the Android reference, which decodes and
  re-encodes (V-15).
- Contract suites: the PCM capture hand and the voice recorder on each
  platform; the codec on its native and WASM builds; the record session's,
  which the fake in the core and the implementation in `mpx_capture` pass.
- ADR 0007 is amended.

## Unverified

Capture through the shared device layer ran on silent devices only: nobody has
heard Windows or Linux, and the level and "device lost" are unverified there. The
hand of iOS and macOS ran its contract and the recorder's over silence, on macOS 26
and in an iOS 26.4 simulator with the real session; **its input unit has never
given a sound**, on either. In the simulator, with access granted there, the unit
hung as it was initialised, before any sample was played, and after 9 s the system
ended the app ("RPC timeout. Apparently deadlocked"): a system question stood
unanswered on the Mac's screen, most likely the Mac's own about the simulator's
microphone. A session for a recording was given at once, but never after a sample
had been loaded, the same as in 0018. Android's hand passes its JVM tests, and
on a Samsung SM-S938B (Android 16) its contract and the recorder's over silence;
over the real microphone it gave sound and one voice, a few seconds in all, heard
by nobody. It opened in 57 ms and closed in 63 (medians of 10, a debug build). The
headset's microphone has not run. What is known before a round's camera is open ran
on that phone with no access, with the camera's or the microphone's alone and with
both: whether a question is due in under 4 ms, both cameras in 14 to 17 ms at the
first look. A session's steps followed it (`record_start_test`), a stand-in giving
the person's answer: the system's own question was not put. Not checked
on a real iPhone: routes, Bluetooth, a call, levels. The
worklet path ran in Chrome: on a Linux runner with the browser's made-up device,
on a Mac with a stream made in the page. Safari, Firefox and a real
microphone in a page are unverified. The codec's WASM build has run in Chrome and in a WebKit build, not
in Safari itself or in Firefox. The codec's
binary size on Windows and Linux is unmeasured, and the library has not run
there or on an iPhone; on the Android phone its contracts pass.

## Open in implementation

- A round writer whose file can be read while it grows, and its layout:
  later work, not this ADR's.
- The look and motion of a control: ported from the reference's draw code
  with a device loop, no prototype.

## Provenance

Audio map (chat_scroll_view `.scratch/audio/`): decisions `07` (what is in and
out), `09` (the codec package), `11` (voice recording), `14` (the Android
delta: encoder, paging, dictation), `17` (capture backends), `23` (contracts
and conformance), `24` (resolutions R1, R15 and R19); the feature table
`table.md` (rows R, V-07 to V-19, V-56).

## Related

ADR 0007 (capture), 0012 (transfers), 0015 (the sound arbiter), 0016 (audio
playback).
