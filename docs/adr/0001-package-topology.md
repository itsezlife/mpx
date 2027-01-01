# ADR 0001: Package topology of mpx

mpx is a pub workspace of thirteen packages: eleven under the `mpx_` prefix, the
bytes cache `http_bytes_cache`, and the umbrella `mpx`. A package boundary
stands only where a host would otherwise pay for what it does not use: heavy
native code, platform permissions, or a standalone pure-Dart library. Logical
layers are folders inside a package. Native code lives in the package that
uses it. The umbrella is a composition root that re-exports nothing.

**Status**: Accepted (decided with the maintainer 2026-11-10; package set
reduced from eighteen to eight on 2026-11-13; `mpx_library` added by ADR 0011
on 2026-11-20; `mpx_svg` added on 2026-11-22; `mpx_transfer` and the core
seams `MediaPreparation` and `TrackedTransfers` added by ADR 0012 on
2026-11-26; `mpx_editor`, `mpx_segmentation` and the editor's seams added by
ADR 0014 on 2026-12-24, see [the amendment](#amendment-media-editor-2026-12-24);
`mpx_cues` and `mpx_opus`, and the sound arbiter, the codec seam and the
record session's contract in `mpx_core`, proposed by ADR 0015 to 0018 on
2026-12-26, see [the amendment](#amendment-audio-2026-12-26-proposed))
**Relates to**: 0002, 0003, 0004, 0005, 0006, 0007, 0008, 0009, 0011, 0012, 0014,
0015, 0016, 0017, 0018

## Context

Media code lives in chat_scroll_view today: `catalog_assets` (about 16k lines,
209 declarations), three decoders, two native leaves and `frame_texture`. All
of them are close to product-neutral. The chat traces are a `chat_` prefix in
native symbols and channel ids, the presets and budgets named after emoji,
stickers and panels, the glyph atlas and the embeds. A separate bytes cache,
image_bytes_cache, lives in its own repository. The map asks for one media
monorepo that any app can use, with image_bytes_cache moved in, and the chat as
a consumer. Two package names (`lottie_native`, `player`) are taken on pub.dev,
so the set needs a prefix.

A first cut gave every logical layer its own package (identity, fetch adapter,
frame texture, each decoder, each native library, player and player backends,
feed, viewer, capture and capture backends, device signals): eighteen in all.
Most of those boundaries cost the host nothing to cross, so they bought
version and publish overhead without saving any host a dependency.

## Decision

### Packages

| Package | Kind | Owns |
| --- | --- | --- |
| `http_bytes_cache` | Dart + native reader | Whole and ranged resources, one disk store with named quotas, HTTP middlewares, the native reader of ranged resources (ADR 0002) |
| `mpx_core` | Plugin | `MediaKey`, `MediaDescriptor`; asset cache, pipeline, playback clock and pause layers, budgets, visibility, texture seam and the platform texture hosts, placeholders, the engine image decoder (ADR 0003); the `MediaPreparation` and `TrackedTransfers` seams and the preparation values they carry (`PreparationInput`, `PreparationIntent`, `CompressionPreset`, `PreparedMedia`) (ADR 0012) |
| `mpx_lottie` | Flutter + build hook | Vector animation `Decoder`, frame cache, Rust library over tlottie |
| `mpx_video_decoder` | Flutter + build hook | Software video `Decoder` for silent loops, FFmpeg + libvpx library, decode-only |
| `mpx_svg` | Flutter | SVG `Decoder` for `MediaKind.vectorImage`: a sanitizer and limits for untrusted SVG, a compile on a worker isolate, a raster at the spec |
| `mpx_opus` | Flutter + build hook, optional | The Ogg/Opus codec over libopus, libogg and opusfile: the core's `OggOpusCodec` seam (ADR 0017) |
| `mpx_cues` | Flutter, optional; a plugin | The sample player and the haptic player: short samples from an asset or a file, each a passing claim with the core's arbiter, and eleven haptic kinds (ADR 0018) |
| `mpx_player` | Plugin | Player pool, leases, audio owner (ADR 0004); Media3 ExoPlayer and AVPlayer backends reading through the bytes cache's native reader; feed modes, knobs and preload staging (ADR 0005) |
| `mpx_ui` | Flutter, optional | Fullscreen viewer with its own tokens (ADR 0006); feed list and pager widgets (ADR 0005) |
| `mpx_library` | Plugin, optional | The device media library (access, albums, paged assets, changes, originals) and the file intake (system file dialog, system camera, drop, paste); library keys and their fetcher (ADR 0011) |
| `mpx_capture` | Plugin, optional | Compression, still preparation, the camera session and round video; CameraX, Media3 Transformer, MediaCodec and AVFoundation capture code (ADR 0007, 0011); the `MediaPreparation` implementation over `MediaPreparer` |
| `mpx_editor` | Flutter, optional | The media editor over the core's edit recipe: engines, render, session, shell, skin and shaders (ADR 0014) |
| `mpx_segmentation` | Plugin, optional | The core's `SubjectSegmenter` over the system's models: ML Kit subject segmentation through Play services on Android, Vision's foreground instance mask on iOS 17 and macOS 14 (ADR 0014) |
| `mpx_transfer` | Plugin, optional | Transfer jobs (uploads, tracked downloads) and their query on the `Transfers` facade; the journal; the upload scheduler with lanes; the `UploadTransport` seam and its multipart, tus and numbered-parts adapters; publish jobs and the publisher registry; the `TrackedTransfers` implementation; the OS envelope's native part (Android user-initiated job and `dataSync` service with their notification, iOS continued-processing and background tasks) (ADR 0012) |
| `mpx_speech` | Flutter package, optional | The core's seams of speech on the device: models, languages, sound, and the one engine over `tinyasr` the recognisers share (ADR 0020) |
| `tinyasr` | Dart + build hook, optional | An unofficial client of the tinyasr speech recognition library, and the library (ADR 0019) |
| `mpx` | Plugin | Composition root `MpxStack.create(...)`; the `ContentFetcher` adapter `BytesCacheFetcher` over `http_bytes_cache`; device signals (network class, power saving, thermal status); the set's README and example app |

### Dependency direction

Arrows point at the dependency.

```
mpx_lottie         -> mpx_core
mpx_video_decoder  -> mpx_core
mpx_svg            -> mpx_core
mpx_opus           -> mpx_core
mpx_cues           -> mpx_core
mpx_player         -> mpx_core, http_bytes_cache
mpx_library        -> mpx_core
mpx_editor         -> mpx_core
mpx_segmentation   -> mpx_core
mpx_speech         -> mpx_core, tinyasr
mpx_ui             -> mpx_player, mpx_core, mpx_library, mpx_editor
mpx_capture        -> mpx_core, http_bytes_cache
mpx_transfer       -> mpx_core, http_bytes_cache
mpx                -> mpx_core, http_bytes_cache
tinyasr            -> nothing here
```

- `mpx_transfer` reuses `http_bytes_cache`'s HTTP client, retry backoff,
  worker isolate and ranged sparse storage; download bytes stay in the cache.
- It takes `mpx_core` for `MediaKey`, the `AssetTransfer` value surfaces read,
  and the two seams.
- No other edge follows from it. `mpx_capture` and `mpx_library` already
  depend on `mpx_core`, which is all the seams need. There is no
  `mpx_transfer -> mpx_capture` edge and no `mpx -> mpx_transfer` edge.

`mpx_core` and `http_bytes_cache` never depend on each other; `mpx` joins
them. `mpx` never depends on `mpx_lottie`, `mpx_video_decoder`, `mpx_svg`, `mpx_opus`,
`mpx_cues`, `mpx_player`, `mpx_ui`, `mpx_editor`, `mpx_segmentation`, `mpx_library`,
`mpx_capture` or `mpx_transfer`: the
host passes decoders into the stack and wires the optional packages itself,
so taking `mpx` never links FFmpeg, Media3, camera or transfer code.

### Core seams between optional packages

Optional packages that must work together meet at a seam in `mpx_core`,
never through an edge between them. The host wires the implementations in
its composition root.

| Seam | Shape | Implemented by | Taken by |
| --- | --- | --- | --- |
| `MediaPreparation` | `prepare(input, intent)` → a handle with progress, cancel and the prepared file | `mpx_capture` | `mpx_transfer`'s `PublishJob`, through its constructor; without it only already-prepared items are accepted |
| `TrackedTransfers` | `download(key, {origin: user \| auto})`; `watch(key)` → `ValueListenable<AssetTransfer>` in both directions (`receiving` for a download, `sending` then `sent` for an upload whose source has this key); `cancel(key)` (an upload's cancel goes to the job's owner); `leaseFile(key)` → `Future<ContentFileLease?>` | `mpx_transfer` (`leaseFile` over the cache's `leaseFile`) | `AssetBinding`, from the cache scope (without it a download is untracked); `mpx_library`'s `MediaSaver.saveContent(keys)` |

Bindings know no jobs, directions or publish jobs; the mapping from the
implementation's job state to `AssetTransfer` lives in the implementation.
`ContentFileLease` (a file path and `release()`) is an `mpx_core` value
beside the seam; it adds no edge. The preparation values the first seam
takes live in `mpx_core` with a stable serialisation; `mpx_capture` uses them
and does not re-export them. `mpx_transfer` maps a `MediaKey` to the bytes
cache's key through a `cacheKeyOf` function the composition root passes,
the same mapping `mpx`'s fetcher uses, so no edge to `mpx` is needed.

### When a package boundary stands

| Reason | Packages it separates |
| --- | --- |
| Heavy native code a host may not want | `mpx_lottie` (Rust), `mpx_video_decoder` (FFmpeg), `mpx_player` (Media3), `mpx_segmentation` (the ML Kit client), `mpx_speech` (the recogniser, through `tinyasr`) |
| Platform permissions | `mpx_capture` (camera, microphone), `mpx_library` (photo library, the camera through the system camera intent), `mpx_transfer` (user-initiated data transfer jobs, the `dataSync` foreground service, background task registration; the host declares the permissions when it asks for `system` durability) |
| A standalone pure-Dart library with value outside media | `http_bytes_cache`, `tinyasr` |
| A dependency that constrains the host's resolution (an exact upper bound on a common package) | `mpx_svg` (the SVG compiler pins `xml` exactly) |
| Large optional UI | `mpx_ui`, `mpx_editor` |
| Wiring that would otherwise force an edge between two of the above | `mpx` |

Anything else is a folder under `lib/src/`. A new package needs one of these
reasons.

### What stays in chat_scroll_view

| Stays | Note |
| --- | --- |
| `content_model` | Rich text, collections, packs, library, `ContentKey` and `ContentDescriptor`; stays pure Dart and takes no mpx dependency |
| `ContentKey` to `MediaKey` mapping | Chat-side, where the chat builds its stack |
| Glyph atlas | Emoji-specific; its own chat-side package |
| Inline and content embeds | Message-text concerns |
| Emoji, sticker and panel presets and budgets | Hosts supply presets to the core |
| `chrome_foundation` | The viewer takes tokens from the host instead |

### Rules

| Rule | Detail |
| --- | --- |
| No re-exports | A package never re-exports another package's API; `mpx` is no exception |
| Fakes | Exported only from `testing.dart`; `flutter_test` stays a regular dependency |
| Native code | Lives in the package whose Dart code calls it; plugins are single, not federated; a plugin may also carry a build hook |
| Native names | C symbols, libraries, asset ids, channel ids and env vars start with `mpx_` / `dev.mpx.` / `MPX_` and the component that owns them (ADR 0009) |
| Optional layers | `mpx_ui`, `mpx_editor`, `mpx_segmentation`, `mpx_speech`, `mpx_library`, `mpx_capture` and `mpx_transfer` are opt-in; nothing below imports them, and none of them imports another except `mpx_ui -> mpx_library` (for its library grid) and `mpx_ui -> mpx_editor` (for the picker's viewer). They meet at seams in `mpx_core` |
| Identity | Media is keyed by `MediaKey`, never by URL |

`mpx_transfer` follows ADR 0008: one package, not federated, with Swift
Package Manager support; fakes and contract suites in its `testing.dart`;
native names under the owning component's prefix. Its Android manifest
declares the `JobService` and the `dataSync` service as components and no
permissions, as `mpx_library`'s declares none (ADR 0011). A host that wants
`system` durability declares the permissions from the README and files the
Play declaration; without them the engine runs the job `inProcess` with one
debug warning. ADR 0008 lists it among its plugins and in its publish order,
after `mpx_core` and `http_bytes_cache`.

## Why

- Splitting by host cost rather than by layer is how media libraries on
  pub.dev split (a core plus one package per heavy native dependency). A layer
  boundary inside one package is still enforced by imports and tests.
- The core owns its key so the portable set takes nothing from the chat:
  `content_model` is pure Dart and cannot depend on a Flutter core, and its
  `ContentKey` carries chat variants (Unicode emoji). Mapping one key to the
  other at the chat's composition point is a few lines.
- The frame texture hosts and the engine image decoder are small and every
  host that decodes needs them; folding them into the core makes the core a
  plugin and saves two packages.
- A decoder and its native library change together; one package means one
  version and one release.
- Feed policies are rules over the player pool (prepared budget, sound owner,
  preload stages), so they live with the pool; the widgets that draw a feed
  belong with the viewer as optional UI.
- One bytes cache for every kind gives one eviction and one budget. All three
  messenger clients keep streamed video and small media in one store.
- The player sits over the core so it shares the clock, pause layers, budgets
  and visibility the decoders already use, instead of growing a second set.
- The player depends on the cache directly because the cache owns the ranged
  resource and its native reader end to end; a seam through the core would add
  a hop on the hot read path for no second implementer.
- `mpx` holds the fetch adapter and the device signals because both are wiring
  between packages that must not know each other. A host with its own fetcher
  and its own signals uses the core without `mpx`.
- The viewer taking its own tokens keeps `chrome_foundation` and its chat
  palette out of a portable package.
- `http_bytes_cache` drops the prefix because it caches any HTTP bytes and is
  useful outside media.

## Rejected

| Alternative | Why not |
| --- | --- |
| One package per logical layer (eighteen packages) | Version and publish overhead with no host saving a dependency |
| An identity leaf shared with `content_model` | A ninth package to keep a chat key with chat variants in the portable set |
| `content_model` as part of the portable set | Drags rich text, collections, packs and library into every media host |
| Separate native packages beside their decoders | They change and release together; no host takes one without the other |
| One `mpx_video` package with the software decoder and the player | A host with silent loops only would link Media3; a host with the player only would link FFmpeg |
| Feed policies and widgets in one package | Splits the pool's budget rules from the pool, or puts widgets under the player |
| A second cache for streamed video | Two budgets, two evictions, two network stacks |
| Platform media caches (Media3 `SimpleCache`) | Owns its folder and deletes foreign files; no HTTP validation |
| Federated plugins | Two to four packages each with no outside platform maintainers |
| Moving the glyph atlas to mpx | Keyed by emoji catalogue; no other consumer |
| Viewer depending on `chrome_foundation` | Couples a portable package to the chat's theme |
| Fetch adapter in the core or in the cache | Puts networking in the core, or a core dependency in a standalone cache |
| Player reaching the ranged store through the core's fetch seam | The read path is native and blocking; the fetch seam is whole-resource Dart |
| `mpx` depending on the decoders and the player | Every host using the root links FFmpeg and Media3 |
| Umbrella that re-exports the set | Breaks the no-re-export rule for one convenience |

## Consequences

- `catalog_assets` splits three ways (core, glyph atlas, chat presets and
  embeds); its name goes away.
- `content_model` keeps its key; the chat maps `ContentKey` to `MediaKey` where
  it composes its stack.
- `mpx_core` is a plugin, so a pure-Dart host cannot use it; that was already
  true of the Flutter core.
- The native ABI, asset ids, channel ids, worker names and env vars change
  once, during the move (ADR 0009).
- Hosts either compose the stack themselves or call `mpx`'s factory with the
  decoders they want; either way they import the packages whose types they
  use.
- `mpx` is a plugin because it carries the device signals.
- This diverges from chat_scroll_view ADR 020's rule that native code sits in
  leaf packages.
- `mpx_transfer` joins as an optional plugin (ADR 0012). Hosts that upload,
  or that track downloads a user must keep, take it; hosts that only display
  media do not. `mpx_core` gains two seams that the optional packages
  implement and take, so none of them depends on another.

## Amendment: media editor (2026-12-24)

ADR 0014 adds two optional packages and one edge.

| Package | Boundary reason | Owns |
| --- | --- | --- |
| `mpx_editor` | Large optional UI | The media editor's engines, render, session, shell, skin and shaders |
| `mpx_segmentation` | A platform ML dependency (heavy native code) | The system segmentation implementations |

```
mpx_editor         -> mpx_core
mpx_segmentation   -> mpx_core
mpx_ui             -> mpx_editor   (new edge)
```

- `mpx_core` gains the edit recipe's values and codec, export settings and
  the output spec, and the seams: the preparation input's recipe, overlay
  image and export settings; encode pixels; the player's effect chain entry;
  frame at a time; the video surface; segmentation.
- `mpx_capture` builds the flat transcode plan and the native chains and
  implements encode pixels. `mpx_player` implements the effect chain entry
  and frame at a time. `mpx_ui` holds the player-backed video surface.
- `mpx_editor` and `mpx_capture` never import each other: they meet at
  `MediaPreparation` and encode pixels. `mpx_editor` never imports the
  player.
- `mpx_ui -> mpx_editor` joins `mpx_ui -> mpx_library` as the second edge
  between optional packages. `mpx` depends on neither new package.
- `mpx_editor` and `mpx_segmentation` are in the workspace and in the tables
  above, the `mpx_ui -> mpx_editor` edge with the picker's editor. The editor's
  shaders reach an app only through its own dependency, so an app that turns
  the editor on depends on `mpx_editor` itself.

## Amendment: audio (2026-12-26, proposed)

ADR 0015 to 0018 add two optional packages; no edge appears between optional
packages. The tables above change as each part is created: `mpx_opus` and
`mpx_cues` are in them.

| Package | Kind | Owns |
| --- | --- | --- |
| `mpx_cues` (built on every platform) | Plugin, optional | The sample player and the haptic player: short samples from an asset or a file per platform, eleven haptic kinds; every sample a passing claim with the arbiter (ADR 0018) |
| `mpx_opus` (built) | Build hook, optional | The Ogg/Opus codec over libopus, libogg and opusfile: encode, decode, the waveform from PCM and from a file, crop and join; a WASM build for the web; implements the core's codec seam (ADR 0017) |

```
mpx_cues  -> mpx_core
mpx_opus  -> mpx_core
```

`mpx` depends on neither. `mpx_player` and `mpx_capture` depend on neither:
they take the codec through the core's seam.

Reasons the boundaries stand:

| Package | Reason |
| --- | --- |
| `mpx_cues` | Platform permissions (vibrate) and native code a host that only shows video does not want. A host that wants only cues takes `mpx_core` and `mpx_cues`: no Media3, no camera, no codec |
| `mpx_opus` | Heavy native code a host may not want |

Core seams gained:

| Seam | Shape | Implemented by | Taken by |
| --- | --- | --- | --- |
| Sound arbiter | file a claim (kind, needs) → a handle with verdicts; a listenable "who sounds now"; typed refusals; replaceable table presets | `mpx_core` itself (pure Dart core, native hands) | `mpx_player`'s pool and shared player, `mpx_capture`'s recorders, the recorded preview's player, `mpx_cues`, a host (a call claim) |
| Codec (`OggOpusCodec`) | Ogg/Opus encode and decode, waveform, crop and join | `mpx_opus` | `mpx_capture`'s voice recorder and `mpx_player`'s PCM path, each through the host's composition root, as decoders are handed today |
| Record session | intents in, a sealed phase out, cue events; with it the recorded take, the take store and send seams, the pure record gesture policy and the camera picture as a texture handle | `mpx_capture` | a record control in any UI package, through the host's composition root; never by an import of `mpx_capture` |

The arbiter lives whole in the core because it is where optional packages
meet: the player, the recorder and the cue player all need it and none may
depend on another. It is light and asks for no permission. The cost is
accepted: every mpx host links the session code.

The record session's contract is in the core for the reason the codec seam
is: a package above (a UI package with a record control) must not link the
optional package behind it. The contract is pure Dart, with no permission
and no native code, so the core stays light; the camera and microphone code
stay in `mpx_capture`, which only a host that records adds.

Declarations stay with the part that needs them: the microphone string and
the Android microphone service type with the recorder; the audio background
mode and the media playback service type with the background player; the
vibrate permission with the cues. Taking one part never brings another's.

What a host can take alone:

| Wanted | Packages |
| --- | --- |
| Cues only | `mpx_core`, `mpx_cues` |
| Video as today | `mpx_core`, `mpx_player` (an arbiter with one claim kind) |
| An audio player with a queue | `mpx_core`, `mpx_player`; `mpx_opus` if the files are Ogg/Opus where the system cannot play them |
| A voice recorder under its own UI | `mpx_core`, `mpx_capture`, `mpx_opus` |
| A record control in a UI package, no recorder linked | `mpx_core` (the contract and its fake); the host that records adds `mpx_capture` and `mpx_opus` |

The optional-layers rule gains `mpx_cues` and `mpx_opus`: nothing below
imports them and neither imports another optional package.

Platforms: `mpx_player` and `mpx_capture` gain Windows, Linux and the web
for audio (ADR 0016, 0017); on Windows and Linux through a build hook and
FFI, with no plugin class.

### What it changes above

| Where | Before | Now |
| --- | --- | --- |
| Summary | thirteen packages, eleven under the `mpx_` prefix | fifteen, thirteen under the prefix |
| `mpx_core` row | its owns list | also the sound arbiter (claims, verdicts, the arbitration table and its per-platform presets, "who sounds now", typed refusals) with its native hands (the iOS session, Android focus and communication device, the desktop's output and input device layer, the web's cross-tab pause, proximity); the codec seam; an audio media kind; the record session's contract in pure Dart (intents, the sealed phase, cue events, the recorded take, the take store and send seams, the record gesture policy, the camera picture as a texture handle; ADR 0017) |
| `mpx_player` row | "Player pool, leases, audio owner (ADR 0004)" | player pool, leases (ADR 0004); audio-only engines, the shared player, its queue, the now-playing publisher (ADR 0016). The audio owner is the arbiter (ADR 0015) |
| `mpx_capture` row | compression, still preparation, the camera session and round video | also the voice recorder, the PCM capture hand and the record session's implementation over the core's contract (ADR 0017) |
| "Platform permissions" row | `mpx_capture`, `mpx_library`, `mpx_transfer` | also `mpx_cues` (vibrate). `mpx_capture`'s microphone is asked alone, apart from the camera (ADR 0007 amendment) |
| "Heavy native code" row | `mpx_lottie`, `mpx_video_decoder`, `mpx_player`, `mpx_segmentation` | also `mpx_opus` (libopus, libogg) |

### Consequences

- The desktop device layer is native code in the core, built by a hook of the
  core's own for Windows and Linux only (macOS on request). The phones' core is
  unchanged (ADR 0015, "Built as").
- `mpx_ui` gains a hook for its own haptic calls (ADR 0018); no edge.

### Open

- Whether a desktop app that plays no sound should be able to leave the device
  layer out: it is about 200 KB.

## Settled in implementation

- Names: `MpxStack` (composition root) and `BytesCacheFetcher` (fetch
  adapter). The host names URLs through a `MediaLocator`; heavy decoders come
  from an `MpxDecoderFactory` built over the stack's clock and textures, so
  `mpx` keeps no edge to them. The example app depends on the decoders: it
  shows the set, it is not part of `mpx`.

## Open in implementation

- Whether `mpx_video_decoder` takes a shorter name.

## Provenance

Planning tickets `07`, `08`, `14` (with the `http_bytes_cache` addendum),
`15`, `17` (player edge), `18` (fetch adapter), `20` (umbrella), `21` (device
signals), `24` (native names), `27` (fewer packages); research
`07-current-inventory`, `15-pub-facts.md`. chat_scroll_view
ADR 020 (topology) and its native-leaf rule.

## Related

ADR 0002 (bytes cache), 0003 (core and decoders), 0009 (migration), 0011
(library, intake, preparation and picking), 0012 (transfers and publish
jobs).
