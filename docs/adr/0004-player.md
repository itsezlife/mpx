# ADR 0004: The player

`mpx_player` plays the item that has sound: the viewer's video, the focused
reel, a round video with sound. Players live in a pool keyed by `MediaKey`.
Surfaces lease a player and attach views, so a hand-off keeps position, buffer
and sound. One audio owner per app allows at most one audible player. The
native backends are Media3 ExoPlayer on Android and AVPlayer on Apple, each
rendering into its own texture and reading bytes through the bytes cache's
native reader. Apple v1 plays progressive MP4 only. v1 runs from Android API
24, iOS 15 and macOS 12.

**Status**: Accepted (decided with the maintainer 2026-11-10; amendment
proposed by ADR 0015 and 0016 on 2026-12-26: the audio owner is the sound
arbiter, audio-only engines, the engine contract in two parts, see
[the amendment](#amendment-under-the-sound-arbiter-and-players-without-a-picture-2026-12-26-proposed))
**Relates to**: 0001, 0002, 0003, 0005, 0006, 0015, 0016

## Context

Both mobile messenger clients run two tiers: a software decoder for many silent
loops, and a hardware player for the one item with sound. The silent tier
exists (`mpx_video_decoder`, the CPU texture pool). The hardware tier does not.
The Flutter engine accepts an Android `SurfaceProducer` (zero-copy through a
PRIVATE ImageReader on API 29+) and an Apple `FlutterTexture` pulling
`CVPixelBuffer`s, where NV12 is always converted as BT.601 8-bit. A BufferQueue
has one producer at a time, so a player cannot write into the CPU pool's
surfaces.

## Decision

### Ownership and API

| Area | Decision |
| --- | --- |
| Pool | `PlayerPool` keyed by `MediaKey`. Players are leased like assets |
| Lease | `PlayerLease` from the pool by key. Commands on the lease: play, pause, seek, speed, loop, volume |
| Surfaces | Bubble, feed cell, viewer and PiP attach views to one player. Several may attach at once |
| State | One immutable `PlayerState` through Flutter's `ValueListenable`: phase, play wish, buffered ranges, video size and quarter turns, texture, settings, error |
| Playhead | Read per frame, never pushed as events |
| Budget | `PlayerBudget(active, prepared)`; past the capacity the coldest non-playing engine is released (unleased, then unshown, then least recently used), keeping its position. Feed and viewer policies fill it; device class and decoder-instance caps bound it |
| Core | Follows the core's clock pause layers and visibility; one texture per player, outside the CPU texture pool and its budget |
| Bytes | Through the ranged resource of `http_bytes_cache` (ADR 0002). Edge `mpx_player -> http_bytes_cache`, Dart and native code alike; the player owns no range protocol of its own |

### Sound

| Area | Decision |
| --- | --- |
| Audio owner | One per app, inside `mpx_player`. A new audible player silences the previous |
| System focus | Calls, other apps, headphones handled by the audio owner |
| Implemented as | The pool itself is the owner (`PlayerPool.soundOwner`); audible = playing, volume above 0, not ended; a new owner pauses the previous; muted players play beside it. Platform focus through `PlayerBackend.audioFocus` (`AudioFocus`: `request`, `abandon`, `changes` of `gained` / `lost` / `interrupted` / `outputRemoved`). An interruption (a duck request included: video is often speech) pauses and resumes on `gained`; `lost` and `outputRemoved` pause for good. Leaving the screen: `PlayerPool.onSoundOwnerLeftScreen(key)`, fired when the owner's last view goes and none takes it in the same turn; pauses when the host passes none |
| Leaving the screen | The host decides: pause or PiP |

### Hand-off with the software path

Bubble (silent loop, software decoder) to fullscreen: the player starts at the
bubble's position, and the bubble's frame shows until the player's first frame.
On close the bubble continues from the player's position.

### Backends

| Need | Android | iOS / macOS |
| --- | --- | --- |
| Engine | Media3 ExoPlayer | AVPlayer + `AVPlayerItemVideoOutput` |
| Texture | Own `SurfaceProducer` per player; handle surface cleanup and re-attach | BGRA with BT.709 colour properties on the output settings into an IOSurface `FlutterTexture`; pulled on a display link. Never NV12 |
| Rotation | `Format.rotationDegrees`, applied in Dart | `preferredTransform` baked in |
| HDR | `KEY_COLOR_TRANSFER_REQUEST` to SDR on API 31+; else SDR-clipped | Tone-mapped to BT.709 SDR by the output settings |
| Bytes | Custom `DataSource` over `http_bytes_cache`'s native reader | `AVAssetResourceLoaderDelegate` on a custom scheme, `isByteRangeAccessSupported`, over the same native reader (MP4 in v1) |
| Feeds | `DefaultPreloadManager`, 1 active + up to 2 prepared, capped by `getMaxSupportedInstances` | `preferredForwardBufferDuration` |
| PiP | Activity PiP; the texture keeps playing | Hidden `AVPlayerLayer` on the same player for `AVPictureInPictureController` |
| Background audio | `MediaSessionService` | `.playback` session, audio background mode, hidden layer |
| Robustness | Hardware decoder probe before choosing a quality; on an AV1 decoder failure, persist it, drop AV1 qualities, re-prepare | None extra |
| Minimum | API 24. API 24-28: the engine's copying texture path (slower, functional); zero-copy from API 29; HDR tone-mapping from API 31 | iOS 15, macOS 12; everything above is available there |

### Apple HLS

A probe on macOS 26.6.1 and the iOS 26.4.1 simulator showed that AVPlayer sends
HLS playlists, init sections and segments to the resource loader, but fails with
CoreMedia `-12881` on any segment bytes the delegate serves itself. Playlists
through the loader work; segments work only as `http(s)` (a 302 redirect to
`https` plays, a redirect to `file://` loops). Progressive MP4 through the
loader plays end to end with ranged requests. Apple v1 is therefore progressive
MP4 only. HLS later goes through a loopback HTTP proxy that serves segments from
the bytes cache, with playlists still through the loader.

## Why

- ExoPlayer and AVPlayer bring A/V sync, seek, speed, loop, PiP and HDR
  handling with the least native code. The Android client stays on ExoPlayer.
- BGRA with BT.709 sidesteps the engine's BT.601-only NV12 path and does the
  colour conversion on the GPU inside AVFoundation.
- A pool keyed by content means the bubble, feed and viewer never hold two
  decoders for one file; hand-offs do not restart.
- One audio owner matches the single sound-carrying player of the messenger clients.
- Reading through the cache's own native reader keeps the range protocol in
  one package and the hot read path native.
- The minimums match Flutter and the chat app; API 24-28 devices still play,
  only without zero-copy.

## Rejected

| Alternative | Why not |
| --- | --- |
| Raw MediaCodec | Rebuilds extraction, audio clock, seek, ABR and buffering that ExoPlayer has |
| libmpv / media_kit | Safe hwdec copies back to RAM on Android; GLES on Apple |
| better_player | Deprecated texture API; a feature checklist only |
| Platform views (`SurfaceView`, `AVPlayerLayer`) | Hybrid composition cost; textures suffice |
| HW players for every inline clip | Decoder-instance limits and black frames while scrolling |
| Apple HLS through the resource loader alone | Fails with `-12881` on segments |
| FFmpeg + VideoToolbox on Apple now | Kept as the fallback only if WebM/VP9 or software AV1 must play with sound |
| Reaching the ranged store through the core's fetch seam or a host-wired contract | Adds a hop or host wiring on the hot read path |
| Android API 29 as the minimum | Drops devices Flutter and the chat app support |

## Consequences

- `mpx_player`'s native code links `http_bytes_cache`'s native reader and opens it by
  key (ADR 0002).
- Android keeps two texture paths: copying on API 24-28, zero-copy from 29.
- The player has its own texture memory budget beside the CPU pool (7
  ImageReader buffers per producer on Android; a few BGRA buffers on Apple).
- Apple hosts serving HLS content must offer an MP4 alternative in v1.

## Settled in implementation

Tickets 23-26, 28, 29 (2026-11-13).

- **Channel**: Pigeon (`pigeons/player_messages.dart`): ten typed commands
  down, whole state snapshots up (on each change and about once a second
  while playing), audio focus and picture-in-picture events up. Chosen over
  hand-written method channels because three languages share the shapes and
  the generator keeps them in step. The playhead is extrapolated in Dart
  between snapshots; a seek reads at its target until a snapshot echoes its
  id.
- **Backend**: `NativePlayerBackend` in `package:mpx_player/native.dart`
  (imports `dart:ffi` through the reader). The host maps a key to
  `PlayerSource`s (a `RangedRequest`, container MIME, codec), best first;
  the engine publishes the chosen one to `NativeRangedReaders` and hands
  the platform player its cache key.
- **Bytes a player pulls**: `watchSource` opens, per source a player reads,
  the host's account for it (an `AssetOutsideReader` from
  `AssetCacheScope.openOutsideReader`, ADR 0010), told the bytes the
  resource holds as they land and closed when the player lets the source
  go. Two players of one content hold two accounts.
- **Reader link**: Swift and the Android JNI shim mirror the `hbc_api`
  layout and refuse another version (a published plugin cannot include a
  sibling package's header).
- **Apple frames**: a display link (macOS 14+ the screen's, earlier
  `CVDisplayLink`) plus a 15 Hz backup timer whenever the link is silent
  (a hidden or never-foregrounded window), so the first frame is still
  reported. Rotation is baked by a video composition (`quarterTurns` 0).
- **Android**: Media3 1.11.1, one ExoPlayer per player on its own
  `SurfaceProducer`; `quarterTurns` from `Format.rotationDegrees` only when
  the producer does not apply the transform (the zero-copy path). HDR asks
  for SDR tone-mapping (`KEY_COLOR_TRANSFER_REQUEST`) on API 31+. A seek
  cancels the reads blocked for that player. No `DefaultPreloadManager`:
  prepared engines under `PlayerBudget` plus the feed's byte preloads cover
  the warm neighbours without its play-on-its-own-builder rule. Playback
  starts on 100 ms of buffered media (1000 ms after a stall) instead of
  Media3's 1000 / 2000: every read is from the bytes cache's sparse file,
  which fetches ahead on its own, so the defaults only delayed the start.
  Amended 2026-11-17: a player that has not played yet buffers at most
  `PreparedBuffer` ahead (2 s and 2 MiB by default; a capped `LoadControl`
  on Android, `preferredForwardBufferDuration` on Apple, which has no byte
  cap), lifted at its first play, so prepared neighbours fetch little more
  than their first frame and a short start.
- **Texture budget**: one texture per engine, so `PlayerBudget.capacity`
  bounds the player's textures; no separate byte budget.
- **Audio focus**: Android `AudioFocusRequest` and the noisy-output
  broadcast; iOS the `.playback` session's interruption and route-change
  notifications (an interruption that ends without "should resume" is
  `lost`); macOS none.
- **Prepared gate**: `PlayerDevice.budget`: two prepared players on a
  high-class device (media performance class S+, or 8 cores with a 160 MB
  memory class, or 6 GiB) with at least 8 HEVC decoder instances; none
  otherwise. Apple reports no instance counts and gates on class alone.
- **Decoder failure**: Android persists the failed video codec; the engine
  re-prepares the next source from the same position and later engines
  skip that codec.
- **HLS on Android** (ticket 52): `PlayerSource.hls`; Media3's
  `HlsMediaSource` opens the playlist URL and asks Dart for each part over
  Pigeon (`openStreamPart`), the loader thread waiting for the answer
  (interrupted when the load is cancelled). Dart keys each part by its URL
  under the stream's key (`BytesCacheKey.within`). Playlists, and any part
  other than media and init sections (keys), are whole resources resolved
  through the cache's ladder with HTTP revalidation (stale on a network
  failure) and handed over as bytes; segments and init sections are ranged
  resources published to the native reader and withdrawn when the player
  closes them or the engine goes. Apple's probe lists progressive
  containers only, so an HLS source is skipped for the next. DASH is not
  wired (another extension and no data type per request to tell manifest
  from segment).
- **Single frames** (2026-12-24): `PlayerBackend.openFrames(key)` and
  `PlayerPool.openFrames`, the core's `VideoFrameReader` with an owner. A
  reader decodes beside the players and takes no part in the budget; its
  queue is in Dart, one frame at a time on the platform. An exact frame is
  the one that shows at the time, never the nearest: Android finds its time
  with Media3's `MediaExtractorCompat` (past reordered samples; the platform's
  own extractor times samples otherwise than the player does) and asks
  `MediaMetadataRetriever` for that time, Apple uses
  `AVAssetImageGenerator` with no tolerance. Nearby is the closest key frame
  within a second. Not Media3's frame extractor: it gives the first frame at
  or after a time, as a seeked `ExoPlayer` shows. Apple draws a frame in the
  values the player's output gives, which differ by platform (measured on a
  Mac and the iOS simulator, no iPhone): BT.709, but a video that names no
  space as it is, and on a Mac every narrow one. So a paused picture and its frame
  agree within 3 of 255. HDR is brought to SDR in the way of the effect
  chain below, within 1 of the player; Android's is about 10 off (HLG bars).
- **The effect chain on Android** (2026-12-24; read from Media3 1.11.1's
  source and a prototype, not run on a device yet). One effect, set once
  before `prepare` and reading its values on every frame: setting effects again
  in mid-playback draws one more frame and then none.
  - The chain draws nothing until it knows the surface's size, which a bare
    `Surface` does not tell. The renderer gets it as a message, after every new
    surface, and never without one, which fails the renderer. ExoPlayer itself
    sends "unknown" as a size after a surface was cleared; the renderer drops
    that.
  - A decoder sizes its own buffers; the chain draws at the size the surface
    was made with. So the surface is attached only once the format names a size,
    and is let go and made again when that changes.
  - The frame comes out upright, so nothing is left for Dart to turn, and the
    surface has the upright size (`PictureLayout`).
  - HDR is mapped down by Media3, as in an export, where the device can read
    frames as YUV; elsewhere by the decoder, as without a chain.
  - A player without a chain has the renderer, the surface and the first frame
    it had before.
- **The effect chain on Apple** (2026-12-24, measured on a Mac and the iOS
  simulator): an `AVVideoComposition` with `mpx_core`'s `MpxVideoCompositor`,
  the one an export draws with.
  - The item gets its composition before the player gets the item: one set
    later leaves the first frames without it. The compositor takes the values
    when it starts a frame, so nothing is set again in mid-playback.
  - It turns the frame upright too, in place of the composition a turned video
    has without a chain. A frame the player shows and the same frame read are
    equal, HDR included, so Flutter can draw the paused picture.
  - A player without a chain has no compositor.
  - Until a track has its first picture the compositor draws black, in the
    player as in an export. The frame it waits for may come a little after the
    first moment even in a plain file (a B-frame offset with no edit list);
    a composition used to fail there.
- **A player with a chain tells the frame it stands on** (2026-12-24):
  `PlayerState.standingAt`, `VideoSurface.standingAt` in the core. It is
  the time of that frame, not of the playhead, sent only when the texture has
  the frame, and null again only when it has another one. A play or a seek
  alone changes nothing: until the next frame the old one is on the screen.
  Microseconds are rounded up, or they would name the frame before.
- **No frame drawn ahead with an older value is shown.** Both platforms hold
  frames that are drawn already (Apple about a third of a second of them), so
  after a value changed in a paused video, playing on shows the old one.
  Measured on a Mac: ten frames, up to 66 of 255 off. A composition set anew
  does not drop them; a seek does. So after such a change a play starts with a
  seek to the standing frame and moves when that is done, which took up to
  20 ms longer for a small clip. Android does the same by its source, not run;
  while a seek is on its way there, it goes to where that one went.
  A value changed while the video plays still arrives with those frames.
- **A stuck seek on Apple goes by the frame beside** (2026-12-25, measured on a
  Mac, outside Flutter too). While a player with a video composition plays,
  frames are read ahead. Paused and sought to one certain frame about forty
  ahead, AVFoundation asks the compositor for nothing and the seek never ends:
  one target in some 60 to 120 from the places where it happens, always the
  same. Any composition has this, AVFoundation's own too; a player without one
  never did.
  - No tolerance, other time in the frame, pause before the seek or new
    composition helps. Asked again for the same time the player says it is
    there and shows the old frame. A seek to the frame before, and from there
    to the wanted one, does help.
  - So the first seeks of a paused player that has played are given 300 ms, or
    twice the slowest seek so far, and then go that way. A seek asked again for
    the time it is on its way to waits for the first one.
- **Android names a frame by the chain's time**, counted from where playback
  began. The renderer sees both times as a frame goes in and keeps the pair
  (`FrameTimes`). A frame is told of two display frames after its release:
  late is not seen, early would be.
- **Picture in picture**: `PictureInPicture` on `PlayerBackend`; the pool
  counts the window as a view. Apple: a hidden one-point `AVPlayerLayer` on
  the same player in the key window. Android: activity picture in picture
  (`stopPictureInPicture` cannot close the system window there).
- **Background**: without `backgroundAudio` players pause when the app is
  hidden (not while in picture in picture). With it they play on; what keeps the
  app awake and shows it in the system's controls is the now-playing publisher's
  surface (ADR 0016), on Android with `MpxPlaybackService`. Apple needs nothing
  native since frames go to a video output, not a layer.
- A lease may be a companion's (`PlayerPool.lease(isCompanion: true)`): a second
  picture of the video that plays, always silent, which plays without counting
  as one of the active players. It takes a place of the capacity, and is
  forgotten with its last lease, since its file is a passing one.

## Open in implementation

- iOS background-audio rule (visible layer pauses video): unverified, verify
  on device.
- Concurrent decoder limits on Apple: undocumented, measure on device.
- ABR on Android HLS: segment reads are not network transfers to Media3's
  bandwidth meter, so variant choice runs on its initial estimate; it comes
  back with the feed's resolution and quality knobs.
- A pause from outside the app (a media notification, the picture-in-picture
  window's own button) is not mirrored into the play wish yet; the next
  snapshot shows the playhead stopped.
- The loopback proxy for Apple HLS: design and timing.
- Linux desktop and a synchronized stream group (a later effort, kept
  possible): several streams (8–25) on one external master clock with
  per-stream offsets and gaps in time, a Linux backend behind
  `PlayerBackend` (FFmpeg with hardware decode, or libmpv), Linux textures
  through the embedder's texture registrar, memory under a fixed budget.
  Until then new code keeps to: engines accept an injected clock rather
  than owning time; the software path reads through the bytes cache's
  native ranged reader in portable C; no media file is loaded whole into
  memory; HLS parsing sits above the bytes cache, not only inside a platform
  player; the frame-texture API stays platform-neutral.

## Amendment: under the sound arbiter, and players without a picture (2026-12-26, proposed)

Built; what was built and how is [below](#built-as-the-pool-under-the-arbiter)
and in ADR 0016. The V-nn values are those of the audio map's feature table
(chat_scroll_view `.scratch/audio/table.md`).

- **Client of the arbiter.** Each audible player files a claim of its kind
  (video sound, voice message, round message, music) and obeys the verdict:
  go on, go on at a level, pause, stop, wait, refused. A host that takes
  only video gets an arbiter with one kind and the behaviour this ADR had.
- **Engines.** The pool's one engine seam has more implementers: Media3,
  AVPlayer, the PCM path (the bundled codec, a time-stretch that keeps
  pitch, one output layer) and the web's media element. A resolver picks
  one from the item's kind and MIME type (the table is ADR 0016's).
- **Video sound after an interruption on iOS** is per preset. A video-only
  host's preset keeps this ADR's "resume on `gained`"; a preset with message
  sound resumes nobody (ADR 0015).
- **Contract split.** The engine contract suite is a core part every engine
  passes and a picture part only engines with a texture pass. An audio-only
  item reaches `ready` with no texture and no video size.
- **Seam additions.** Pitch kept stated for speed; a volume ramp; the output
  device given by the arbiter; a refused play as a typed outcome; audio MIME
  types carried through.
- **Above the pool.** The shared player with its two slots, the queue and
  the now-playing publisher (ADR 0016).

Rejected for audio, beside this ADR's own list: libmpv on the desktop
(heavy, GPL unless cut down, wants the device for itself, iOS still needs
its own path); decoding every voice to a file the system plays.

### What it changes above

| Where | Before | Now |
| --- | --- | --- |
| Summary | "One audio owner per app allows at most one audible player." | Each audible player files a claim with the sound arbiter and obeys its verdicts (ADR 0015). How many players are audible at once is the arbiter's table |
| Summary | "plays the item that has sound: the viewer's video, the focused reel, a round video with sound"; "each rendering into its own texture"; "v1 runs from Android API 24, iOS 15 and macOS 12" | also items without a picture (voice, music); an engine may have no texture; audio also plays on Windows, Linux and the web (ADR 0016) |
| Sound table, "Audio owner" | "One per app, inside `mpx_player`. A new audible player silences the previous" | The pool is no longer the audio owner. "A new audible player pauses the previous" is cells of the arbiter's table |
| Sound table, "System focus" | "handled by the audio owner" | handled by the arbiter; system events enter its table as arrivals |
| Sound table, "Implemented as" | `PlayerPool.soundOwner`; `PlayerBackend.audioFocus` (`AudioFocus`); "An interruption ... pauses and resumes on `gained`; `lost` and `outputRemoved` pause for good" | `AudioFocus` and the session code move into the arbiter's platform side; engines run with their own focus and interruption handling off; pause, duck, resume or not are verdicts per platform preset |
| Backends table, "Background audio" | "`MediaSessionService`" / "`.playback` session, audio background mode, hidden layer" | The session is the arbiter's. Background and focus rules are per player, no longer one value per backend. The media session is fed by the now-playing publisher (ADR 0016) |
| Why | "One audio owner matches the single sound-carrying player of the messenger clients." | Kept for a video-only host: an arbiter with one claim kind gives that behaviour |
| Settled, "Audio focus" | Android `AudioFocusRequest` and the noisy-output broadcast; the iOS `.playback` session's notifications; macOS none | These are the arbiter's native hands |
| Settled, "Background" | "without `backgroundAudio` players pause when the app is hidden" | A policy per player and platform (V-35) |
| Open | "A pause from outside the app ... is not mirrored into the play wish yet" | Closed by ADR 0016: a pause from outside is mirrored into the slot's wish |

The pool stays the owner of players: budget, leases, textures.

### Built as: the pool under the arbiter

Built 2026-12-26 (`mpx_player`), before the audio-only parts of this amendment.

| Point | Built |
| --- | --- |
| Claim | An audible player (as above) files `videoSound` and gives it up on a pause, a mute, its end or its release. `PlayerPool.soundOwner` is the last player that has one, also while it waits or is paused for a while |
| Waiting | The lease says "playing" at once; the engine starts with the verdict. One that already played muted plays on in silence until then |
| Verdicts | A pause that comes back keeps the claim; any other pause, and a stop, gives it up. A duck lowers the engine, not the volume the host set, at once and not over a time. A refusal pauses and is told to `PlayerPool.onSoundRefused` |
| Which arbiter | `PlayerPool(arbiter:)`. Without one, `PlayerBackend.arbiter`: `VideoSound.arbiter`, the video-only preset over the platform's hands |
| Mode on iOS | `moviePlayback` while only videos sound, as before (`VideoSound.appleSetupOf`) |
| Stance | `PlayerAudioFocus` is gone: how a video takes the sound from other apps is the policy's stance |
| A native pause | ADR 0015, "A reaction armed ahead" |

ADR 0016, "Built as", has the seam's changes for engines without a picture. For
the pool only one is new: a play the platform refuses is told to
`PlayerPool.onSoundRefused` as `activationFailed`.

`PlayerPool.onSoundOwnerLeftScreen` stays, for the pool's videos alone. The
shared player's slots have no view that could leave; what they do as their owner
is left is their own policy (ADR 0016).

The pool's sound tests from before run unchanged in what they expect, over the
real arbiter with the video-only preset of Android and of iOS.

### Open

- This ADR's open item on a Linux backend names "FFmpeg with hardware
  decode, or libmpv" for video. The audio decision rejects libmpv
  for audio on the desktop and leaves the video backend to its own effort;
  the two are to be read together when that effort starts.

## Provenance

Planning tickets `02`, `03`, `09`, `16`, `17` (bytes edge), `26`
(minimum versions); research
`02-hw-player-backends` (engine source, video_player, media_kit,
client players, limits), `03-streaming-cache.md`. Probe source and logs are
in the session scratchpad named in ticket 16.

## Related

ADR 0002 (ranged reads), 0005 (feed budget), 0006 (viewer playback and PiP).
