# ADR 0007: Capture: compression and round video

`mpx_capture`, a plugin, does two things in v1: it compresses a video before send against a shared preset table, and it
records round video messages. The output seam reports bytes written, the final
size and a header-rewritten signal. The finished file is uploaded either by
`mpx_transfer` (ADR 0012), through a transport the host chooses, or by the
host's own uploader. The result lands in `http_bytes_cache` as a local
resource under a local content key so the sender's own item plays at once;
after upload the server key is aliased to it.

**Status**: Accepted (decided with the maintainer 2026-11-10; amended by ADR
0011 on 2026-11-20: still preparation, the 432 preset, the camera session;
amended by ADR 0012 on 2026-11-26: the upload may go through `mpx_transfer`)
**Relates to**: 0001, 0002, 0008, 0011, 0012

## Context

The messenger clients compress every video before send and record round video
messages. Android draws camera frames through GL into a MediaCodec encoder and
writes MP4 with its own muxer; iOS uses AVCaptureSession and
AVAssetReader/AVAssetWriter, never AVAssetExportSession for sending; desktop
uses FFmpeg with libopenh264. Both mobile clients upload while the file grows.
Our FFmpeg build is decode-only under LGPL.

## Decision

### Scope

| In v1 | Not in v1 |
| --- | --- |
| Compression before send, and still preparation (ADR 0011) | In-app camera for regular photo and video (moved into v1 by ADR 0011) |
| Round video messages | Pre-send editor (trim, crop, filters; added by ADR 0014) |
| Progress and cancel | Upload while recording or converting (`mpx_transfer`'s API admits it; it switches on once a writer emits a growing output, ADR 0012) |

### Preset table (the shared contract)

| Preset | Max side | Video kbps | Audio kbps / channels |
| --- | --- | --- | --- |
| 432 (ADR 0011; Android policy only) | 432 | ≤ 750 | 32 / 1 |
| Very low | 480 | 400 | 32 / 1 |
| Low | 640 | 700 | 32 / 1 |
| Medium | 848 | 1600 | 64 / 2 |
| High | 1280 | 3000 | 64 / 2 |
| Very high | 1920 | 6600 | 64 / 2 |

H.264, 1 s GOP. The output bitrate never exceeds the source bitrate.

Which steps a platform offers, and the stills' side limits, JPEG qualities
and thumbnails, are the preparation policies of ADR 0011
(`PreparationPolicy.$Android` / `$IOS` / `$Desktop` / `$Web`).

### Round video

| Value | Default (host-configurable) |
| --- | --- |
| Side | 384-400 px square |
| Video | ~1 Mbps, 30 fps, keyframe every second |
| Audio | AAC 64 kbps |
| Length | ≤ 60 s |
| Controls | Preview, camera switch, pause |

### Platform APIs

| Job | Android | iOS / macOS |
| --- | --- | --- |
| Compression | Media3 Transformer (H.264 + AAC, `Presentation` to preset size, encoder settings for the bitrate, transmux when nothing changes) | AVAssetReader → AVAssetWriter with explicit settings; AVAssetExportSession only for passthrough |
| Round video | CameraX preview → our GL stage → MediaCodec | AVCaptureSession → AVAssetWriter |
| Camera session (ADR 0011) | CameraX Preview, ImageCapture, VideoCapture (its `Recorder` is fine for regular video) | AVCaptureSession: a video data output into the texture, a photo output, AVAssetWriter |

### Output seam

| Field | Meaning |
| --- | --- |
| Bytes written | Grows during encoding |
| Final size | Known at completion |
| Header rewritten | Set at completion when the head of the file changed |
| Progress | Encode position ÷ duration |

The finished file is uploaded by `mpx_transfer` or by the host. The seam
already allows an uploader to start on a growing file and re-send the head:
`mpx_transfer`'s growing `UploadSource` reads these fields, and starts using
them once a writer emits a growing output.

### Into the cache

The output registers in `http_bytes_cache` as a local resource, so the sender's
bubble plays it through the normal pipeline without a download.

| Step | Decision |
| --- | --- |
| Mint | A local key, `MediaKey.local(uuid)` from `mpx_core`, when capture or compression starts |
| After upload | `alias(local, server)` is applied on the cache: when `mpx_transfer` owned the upload, after publish, with the server keys the host's publisher returns (ADR 0012); otherwise by the host. The server key resolves to the same bytes, no copy or move |
| Bubble | Keeps playing under the local key; anyone opening the server key gets the same bytes |
| Release | The local key is released when the message is confirmed, or by normal retention |

### Licences

FFmpeg stays decode-only LGPL. No FFmpeg encoders in v1. Never libx264, libx265
(GPL) or fdk-aac (nonfree). Encoding for desktop later: libopenh264 + FFmpeg's
native AAC, which stays LGPL.

## Why

- Transformer replaces about 1.5k lines of encoder quirk handling in the
  Android client with a maintained library, and transmuxes when no change
  is needed.
- CameraX's `Recorder` cannot set codec, container or size, so round video needs
  our own GL stage into MediaCodec.
- The iOS table has explicit kbps per step, so it travels across platforms;
  the Android source-bitrate ceiling keeps outputs from growing.
- Reporting bytes written now keeps live upload possible without committing v1
  to the uploader changes it needs.
- An alias binds the server identity without a key change under the playing
  bubble and without doubling the bytes.

## Rejected

| Alternative | Why not |
| --- | --- |
| CameraX `VideoCapture` / `Recorder` for round video | Codec, container and size are fixed |
| AVAssetExportSession for sending | No bitrate key; cannot hold the kbps presets |
| Raw MediaCodec + own muxer for compression | Owns every encoder quirk; only needed for live upload, which is not v1 |
| FFmpeg encoders on mobile | Battery, heat, licence surface |
| Upload while growing in v1 | Uploader must accept growing files and re-send part 0 |
| Moving or copying the file to the server key after upload | A key change under the playing bubble, or doubled bytes |

## Consequences

- `mpx_capture` carries CameraX, Media3 Transformer and AVFoundation
  capture code; hosts that skip capture never link them.
- Camera and microphone permissions live here, with one exception (ADR
  0011): `mpx_library`'s system camera intake needs the iOS camera usage
  string, with no session.
- The upload goes through `mpx_transfer` or the host's own uploader; the host
  owns the transport, the server and any server-tuned round video values.
- Thumbnails come from the capture stream and feed the decode tier as stills.
- `MediaKey` has a `local` variant; the bytes cache gains alias
  and release (ADR 0002, 0003).

## Settled in implementation

- The plan (output size, bitrate, passthrough) is computed once in Dart from
  a native probe, so every platform applies one rule: the long side scaled
  down to the step, sides rounded to even, bitrate the lower of the step's
  and the source's, and an H.264 source with neither size nor bitrate to
  change is remuxed. kbps are 1000 bits. Sends are H.264 only; no HEVC in v1.
- A compressed video, re-encoded or remuxed, carries nothing of where, when
  or on what the source was shot (no location, capture date, make or
  model); it keeps its orientation and, on Android, the capture frame rate.
  Android keeps an allowlist in the muxer's metadata hook
  (`CompressionMetadata`), since Transformer copies every `©xyz`, XMP and
  `mdta` entry it reads; Apple's passthrough export gets a metadata list of
  the remux date alone, because left alone it copies the source's location
  and date, and an empty list does not stop that. This matches the Android
  reference, whose `MP4Builder` writes only `mvhd` (dated `new Date()`) and
  the tracks for a re-encode and for a remux (`readAndWriteTracks`) alike,
  and the iOS reference, whose compressed send always re-encodes
  (`MediaEditorVideoExport`, no metadata). What goes as it is (no preset, a
  file, a still the policy keeps) keeps its metadata, as all three
  reference clients send a file as it is. Supersedes the earlier rule that
  a remux keeps its dates.
- Apple writers set `shouldOptimizeForNetworkUse` (index at the front);
  Android compression uses Media3's default muxer, round video the
  platform `MediaMuxer`, both non-fragmented. Every v1 writer changes the
  head of the file at the end, so `headerRewritten` is set on every output;
  the field stays for a later fragmented or growing-file writer.
- **Edited videos** (ADR 0014) run the same path. `TranscodePlan` is the
  compression plan and what the recipe changes, built in Dart and sent flat;
  its wire form and the order a native side applies it in are documented on
  `TranscodePlanEncoder`. Edits no export draws (a colour tool for stills,
  a cutout) are refused while the plan is built, and `PlatformTranscoder`
  refuses every edit on a platform whose native side does not read them.
- Samples are copied when nothing changes a pixel and the source is H.264 at
  or under the step. A trim of the start ends that: a copied one would play
  from its exact frame through an edit list while the frames back to the key
  frame before stayed in the file, so content the user cut could be read.
- Android runs the plan through Media3's own effects. `VideoExport` decides
  the clip, the steps and their order in plain Kotlin, held by JVM tests to a
  table of points Flutter's canvas maps (`frame_map_cases.csv`). The geometry
  is one matrix (`VideoFrameMap`): a stock rotation by a free angle grows the
  frame to whole pixels before the crop. The overlay is scaled to the frame
  while its alpha is premultiplied and handed over straight, because the
  overlay shader multiplies by alpha itself. Media3 starts a clip at the
  first frame at or after its start; the plan wants the one that shows there,
  so the clip starts at that frame and its lead is taken off both tracks
  again (`VideoStep.Lead`, `SoundLead`).
- Colour changes on Android are one more step (`VideoStep.Tone`), after the
  lead and before the overlay and the geometry: the overlay keeps its colours
  and a vignette is measured over the whole frame. The step draws with
  `mpx_core`'s `ToneProgram`, the one the player's effect chain draws with
  (ADR 0014).
- **What moves over the frames** (ADR 0014) is read by one small reader per
  platform in `mpx_core`: Kotlin with its own LZ4 block decoder, as Android has
  none in public, and Swift with the system's. Both show the frame of
  `FrameLoop.frameAt` and are held to one table of times
  (`frame_loops/cases.csv`). A file that is not a whole loop fails the job with
  `damagedFile`, one that is gone with `missingFile`; the form has no checksum,
  so a changed byte that still unpacks to a whole frame is not noticed.
- Android blends it in one GL pass of its own (`VideoStep.Layers`,
  `LayerProgram`), premultiplied, on the frame already cut and scaled: each
  picture is sampled once. Media3's own overlay takes straight alpha, which
  would have to be divided out of every frame and samples badly at the edges.
  Apple blends the same quads after the frame in its one pass. Tests draw both
  shaders on the machine and hold them to Flutter's canvas.
- An excerpt tells the loops how long they have played (`movingOffsetUs`), so
  it shows what the whole shows there.
- **A photo that becomes a video** is no preparation of its own: the plan names
  a picture, and `MediaPreparer` sends a photo with one the way of a video, in
  a video's slot. Android gives Media3 the image as its source; Apple draws the
  still for each output time straight into the writer.
- An encode on Android always asks for tone mapping: left alone, Media3 keeps
  HDR where the device can and then writes H.265 whatever codec was asked
  for. A copy must not ask, since asking makes Media3 encode.
- A portrait output on Android is a landscape stream with a rotation in the
  file (Media3's default, encoders take it more widely); the result reports
  the displayed size.
- Apple draws edited frames with one compositor and one Metal pass
  (`mpx_core`'s `MpxVideoCompositor`, which the player's effect chain uses
  too), compiled from source at first use because a statically linked pod has
  no Metal library. Colours change first, sample by sample before the mean of
  a reduced frame is taken, then come the overlay and the geometry. iOS refuses GPU work in the
  background, so an edited export fails there when the app leaves the
  foreground.
- Tone mapping on Android is Media3's shader from API 29 where shaders read YUV
  (`EXT_YUV_target`), else the decoder from API 31, the player's own order.
  Where there is neither, `SourceVideo.isEncodable` is false for an HDR source:
  only a copy of its samples can be sent, and an encode is refused with
  `PreparationFailed.unsupported` before it starts. A decoder that turns out
  not to map tones fails the job with the same code.
- A picture that begins later than its sound (read from Media3 1.11.1, not run):
  with sound in the output Android holds the first frame from the start, without
  it the lead-in is cut off. Apple shows black for as long as the source has no
  picture. Sound and picture stay together on both.
- An HDR frame reaches Apple's compositor as it is and is converted there with
  a `VTPixelTransferSession`. Left to AVFoundation, a Mac hands over the first
  frame unconverted but named BT.709: the first frame of every edited HDR
  export was a bright flash. iOS 15 has no such session, and there it stays
  AVFoundation's.
- Round video values arrive as a `RoundVideoConfig` the host builds (from
  its server or the defaults).
- macOS: the first camera counts as front, a second as back; permissions
  are the camera and audio-input sandbox entitlements plus the usage strings.
- Capture output moves into the store under `MediaKey.local(uuid).encoded`,
  the fetch adapter's content key, in pieces as a complete ranged resource
  where the store keeps ranges. `mpx_capture` does not depend on `mpx`; the
  host names the server key through the adapter's `cacheKeyOf`.
- A photo's result carries `levelAngle`, the turn that levels it (an
  editor's suggested crop angle): the native side sends which way was up at
  the shutter and the quarter the photo was saved in, one Dart rule
  (`CameraTilt`) makes the angle for both platforms. Nothing is written into
  the file, so a library photo has none.
- An excerpt (`TranscodeRequest.excerpt`) is the plan of the whole video with
  another range and an explicit frame rate; `CaptureVideoExcerpts` serves it to
  an editor. All transcoders of the process share one order: an export cancels
  a running excerpt, and an excerpt asked for during an export fails as `busy`.
  The rule is in Dart, before the native queue, so it holds on every platform.

## Open in implementation

- Thumbnail API: first frame, keyframe strip.
- Size estimate before send.

## Provenance

Planning tickets `06`, `12`, `23` (local key and alias); research
`06-recording-transcoding` (client encoders, iOS preset
table, Android bitrate rules, platform options, FFmpeg licence by encoder).

## Related

ADR 0002 (local resource), 0008 (licences and binaries), 0012 (transfers and
publish jobs).
