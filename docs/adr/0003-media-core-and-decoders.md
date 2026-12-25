# ADR 0003: Media core, identity and decoders

`mpx_core` is the product-neutral part of chat_scroll_view's
`catalog_assets`: asset cache, fetch + decode pipeline, playback clock and pause
layers, budgets, visibility, the texture seam and placeholders. It owns media
identity (`MediaKey`, `MediaDescriptor`) and takes in the frame texture plugin
and the engine image decoder. The Lottie and video decoders move with their
shape intact, each joined with its native library in one package. The feed
decision adds three inputs to the core.

**Status**: Accepted (decided with the maintainer 2026-11-10)
**Relates to**: 0001, 0002, 0004, 0005, 0009, 0010
**Amended**: 2026-11-13, identity and package folds (ticket 27);
2026-11-17, loading stages (ADR 0010);
2026-11-22, vector images (`mpx_svg`);
2026-11-29, memory-scaled budgets and decodes at the cell's size

## Context

`catalog_assets` started as the panel catalog's asset cache and became the
media cache for everything. Its chat traces are data, not structure: presets,
budgets, cache scopes, playback policy defaults and placeholders named after
emoji, stickers and panels, a glyph atlas keyed by an emoji catalogue hash, and
the inline embeds. The decoders implement its seams and take
`ContentDescriptor` from `content_model`, which also holds rich text and
collections. The core already has pause layers, priority classes
(placeholder > visible > preload), lane caps, cancel-on-detach and budgets for
unattached entries. A feed needs more (ADR 0005).

## Decision

### Identity

| Area | Decision |
| --- | --- |
| Home | `mpx_core` |
| Types | `MediaKey` (sealed: `remote(id)`, `external(id)`, `local(uuid)`) and `MediaDescriptor` (key, `MediaKind`, animated, `MediaDimensions`, byte size, duration, `MediaThumbnailRef`, `MediaPreview`, streamable): the meaning of `ContentKey` / `ContentDescriptor` without the chat variants (Unicode emoji), the pack reference and the panel facts |
| Stable form | `MediaKey.encoded`: `<variant>-<id>`, the id percent-escaped as UTF-8 to `A-Z a-z 0-9 . _ ~ -`, so it is a safe file name and bytes-cache key; `parse` / `tryParse` read it back |
| Local keys | `MediaKey.local(uuid)` names a locally produced file from the start of capture or compression; the bytes cache later aliases the server key to it (ADR 0002, 0007) |
| Users | The core, the decoders, `mpx_player`, `mpx_capture` |
| Stays in chat | `ContentKey`, `ContentDescriptor`, rich text, collections, packs, content library; the chat maps `ContentKey` to `MediaKey` where it builds its stack |

### What moves into the core

| From `catalog_assets` | Fate |
| --- | --- |
| Asset cache, spec, readiness, tiered budgets | Core |
| `AssetPipeline`, `ContentFetcher`, `Decoder`, priority lanes | Core; the core has no networking and no dependency on the bytes cache. `mpx` fills `ContentFetcher` from `http_bytes_cache` |
| Playback clock, `PlaybackPauseLayer`, policy | Core; product-named defaults become host-supplied presets |
| Texture seam (`FrameTextureHost`), frame pool | Core, with the platform texture hosts of `frame_texture` |
| `AssetView`, `AssetCacheProvider`, placeholders | Core |
| Glyph atlas (`src/atlas`, `src/glyph`) | Stays in chat, own package; `AssetCacheScope` has no glyph route (`glyphSource`, `systemFonts`, the glyph placeholder): a host draws glyphs beside the scope |
| Inline and content embeds | Stay in chat |
| Emoji, sticker and panel presets and budgets | Stay in chat; the host passes them in |

Barrels: `mpx_core.dart` (everything above, the texture hosts and the image
decoder), `frame_pool.dart`, `testing.dart`. Bare keys resolve through the
core's own `MediaResolver` seam. Type names already carried no product words;
only the product presets (grid cell, inline, emoji-only, single-emoji
sticker) and their constants left `AssetPresets`.

### Decoders, natives, texture

| Today | Lands in | Fate |
| --- | --- | --- |
| `image_decoder` | `mpx_core` | Moves as is, as a folder of the core |
| `frame_texture` | `mpx_core` | Moves; the core becomes a plugin (`MpxCorePlugin`, Android package `dev.mpx.core`); channel id `dev.mpx.frame_texture`; library `libmpx_frame_texture`, C symbols `mpx_frame_texture_*` |
| `lottie_decoder` + `lottie_native` | `mpx_lottie` | Move into one package with a build hook; worker names lose `chat_`; C ABI, Dart symbols, asset URI renamed to `mpx_lottie_*` / `libmpx_lottie`; the frame cache keeps its files and answers the bytes cache's eviction requests for its registered quota (ADR 0002) |
| `video_decoder` + `video_native` | `mpx_video_decoder` | Move into one package with a build hook; stays the software path for silent inline loops; library, symbols and env var renamed to `libmpx_video`, `mpx_video_*`, `MPX_VIDEO_FFMPEG_DIR`; decode-only |

**An encoder beside the decoder.** Amended 2026-12-24. `mpx_video_decoder` also
has the `AnimationEncoder` of ADR 0014, as a second library, `libmpx_animation`
(symbols `mpx_animation_*`): libvpx's VP9 encoder and nothing else, about 1 MB
for each architecture (0.43 to 0.54 MB compressed).

- An app carries it only with `animation_encoder: true` among the package's user
  defines. The decoder stays decode-only and as large as it was.
- Not in the decoder's FFmpeg: that would add the same megabyte to every app.
  Not a package of its own: it shares the pinned libvpx, the toolchains, the
  targets and the hook.
- Its recipe (`native/encoder/build.sh`) reads the decoder's and does not change
  it, and its prebuilts have a manifest and a source hash of their own
  (`native/encoder_prebuilts.json`). So the decoder's published files stay
  valid. The first encoder files are still to be published.
- The WebM is written in Dart; libvpx is BSD-3, so it adds nothing to the LGPL
  duties.

Native names carry the `mpx` prefix and the owning component, so symbols never
collide across packages and name their owner.

A decoder that cannot read a codec reports `DecodeFailure.unsupported`; a
fallback decoder registered for the kind is tried next.

### Core additions from the feed decision

| Addition | Shape |
| --- | --- |
| Visible fraction | A binding reports a fraction, not only visible / hidden. Feeds pick the item in view and gate frame advance (Android floor 0.25) |
| Staged preload | Preload requests carry a stage (metadata, first frame, n seconds), a priority and a cancel; the single `preload` class becomes staged |
| Network and power inputs | Host-fed inputs on the pause layers, like the existing `lowPower`; `mpx`'s device signals are the default source, wired by the stack, never a core dependency |

Implemented as: `AssetBinding.visibleFraction` with a per-surface
`AssetProfile.advanceFloor` (a feed knob passed down, default 0; below it the
binding holds its frame); `AssetCacheScope.preload(key, spec, stage:,
distance:)` with `AssetPreloadStage` `metadata` / `seconds(d)` / `firstFrame`,
read live by producers through `AssetDemand.preloadStage` and `distance`, a
satisfied attempt ending as cancelled; `PlaybackPauseLayer.meteredNetwork` and
`thermalStress` fed through `PlaybackActivity`, outside the standard pausing
set, which together with `lowPower` and `fastScroll` hold back new staged
preload attempts (`AssetCacheScope.preloadPausingLayers`).

### One playback per content that plays

A thumbnail and the fullscreen copy of an animation draw one playback: the
same cache entry, bound twice. Content that plays (an animated image, a vector
animation, a silent clip) is decoded at one spec whatever the box it is shown
in (`AssetPresets.animation`): the content fitted into 512 px, the largest
frame the animation pools hold (a decoder never scales up). Every surface that
shows it playing binds that spec, so they share one decoder and one frame;
nothing catches up and nothing restarts. The price: a thumbnail decodes more
pixels than it shows, and a fullscreen copy is drawn from at most 512 px (a
vector animation renders at 512 for both). A copy whose thumbnail is gone
decodes the same spec anew. `AssetPaintable.playbackPosition` and
`seekPlayback` (through `AssetCacheScope`) read and move an entry's playback:
a player of the same content hands its position back to the loop, with the
picture to show until the loop's frame there is drawn. A silent clip seeks
for real (`mpx_video_seek`): back to the keyframe at or before the position,
then forward to it on the decoder's side, its time standing still until that
frame is decoded. `holdPlayback` stops an entry on its frame while something
else plays the content; `pictureSizeOf` gives the content's proportion.

A surface may take content over from one that loops it and let it come to
rest (a picture handed back from an open picker to the row it came from).
There is no call for it: the new surface attaches the same spec with
`AssetProfile.loop` false before the loop detaches. The entry is one playback,
so the picture goes on from its frame, plays the pass under way to its end and
holds the rest frame. The pass that ends is the one under way, not the first
one since the entry began to play (`AssetPlaybackContract` checks this).
Rejected: a frame index on the binding for the surface to stop at by itself.

Rejected: a second entry at the viewer's size that takes the thumbnail's
phase. A forward-only decoder has to decode its way to the phase, so the copy
showed its first frame or jumped back while it caught up.

### Stills across a resized box

Amended 2026-11-24. A still's spec follows its box (`AssetPresets.media`,
`square`, `round`), and a desktop window being dragged changes the box every
frame. With a spec of the box's exact pixels each frame was a new entry and a
new decode from the stored bytes, and each finished one stayed in the still
budget. Two rules make a drag cost a few decodes:

| Rule | Where | Shape |
| --- | --- | --- |
| Size ladder | `AssetPresets` | Each side of the decode is rounded up to the next rung, three to an octave: a power of two, its 5/8 and its 4/5 (... 256, 320, 410, 512, 640, 820, 1024 ...). A decode is at most about a quarter larger on a side than its box. `maxPixelExtent` holds a rung past it to the cap. `AssetSpec` itself stays exact pixels |
| Covering still | `AssetCacheScope.attach` | A spec with no entry of its own binds the smallest final still of the content, of the same decode mode and variant, at least as large and at most twice as large on each side, and starts no decode. The binding draws it into its own rectangle. Animations keep an entry per spec |

Growing a box from 300 to 600 px decodes four times (320, 410, 512, 640);
shrinking it back decodes nothing.

The Telegram clients differ here. Android keys its memory cache by the size
in dp and decodes again at each new size, showing the old size meanwhile, as
the sibling stand-in does. iOS redraws from the file's bytes in memory, and
its emoji cache scales a larger cached size down. Desktop keeps the decoded
original and only rescales. The web clients pick one of the server's fixed
sizes and let the browser scale. Telegram's server already sizes its photos
(1280 or 2560 px), so a decode is cheap there; content here comes from any
URL, so the size of the decode matters more.

Rejected:

- Debouncing a resize. The sibling stand-in already shows the last decode
  until the new one is ready, and a running decode is cancelled when its last
  binding leaves. A delay adds latency without saving any decode the two
  rules leave.
- Keeping one decode at the content's own size and scaling it at paint. A
  thumbnail would hold a full picture's pixels.
- A larger still answering without limit. A thumbnail drawn from a page's
  decode would pin the page's pixels for as long as it shows.

### Budgets by device memory, decodes by the cell

Amended 2026-11-29. With a few hundred media messages, a chat scrolled to
its end and back decoded every picture again: list cells decoded each
photo at up to 1280 px (about 5 MiB each) into a fixed 24 MiB still
budget, so about five survived off screen.

| Rule | Where | Shape |
| --- | --- | --- |
| Decode at the cell | `AssetPresets.picture` | A picture in a box of any proportion is decoded only as large as the box draws it (covering a cover box, fitted in a contain box), each side on its rung, never above the picture's own size. A 1280 px photo in a 431 px album tile decodes 512 px |
| Budgets by memory | `AssetCacheBudgets.scaled`, `AssetBudgetScale` | Each tier takes a fraction of the memory the platform grants the app, between a floor and a ceiling; a low-memory device gets the floors, an unread one a fallback. The fractions are the host's (the chat's preset); the core has none |
| Reading the device | `mpx`'s `DeviceMemory.read` | Android's memory class, total memory and low-RAM flag; physical memory on iOS and macOS, where the app's share is a 32nd of it (the ratio of an 8 GiB phone's 256 MiB class); nothing on the web and elsewhere |
| Diagnostics | `AssetCacheOp` (category `assets`), `AssetCacheScope.usage` | Budgets, evictions with their reason, re-decodes of evicted content, and a per-tier snapshot |

The Telegram clients: Android sizes one bitmap LRU at `memoryClass / 7`,
capped at 30 MB from a class of 192 MB up and 15 MB below (four fifths
for pictures, one fifth for bitmaps of at most 80 dp, the blurred
thumbnails among them; Lottie frames apart at 10 MB), counting the
bitmaps on screen too, and decodes a cell's photo at the cell's dp times
the density (a power-of-two sample size, then scaled to the width),
ARGB_8888 from a 192 MB class, RGB_565 below. It does no image prefetch
of its own: the list binds the next row a frame ahead. iOS has no
decoded-image budget: the list keeps item nodes within 500 pt beyond each
edge, and a node draws its photo at its own size. Desktop keeps each
view's decoded cell image (at its size times the pixel ratio) and its
media until the view is more than two screens past the visible area. All
three draw a blurred inline thumbnail at once while the picture decodes.

Rejected:

- The Android figures as they are (30 MB at most, on-screen bitmaps
  counted): the cap dates from bitmaps in the Java heap; the core's budget
  counts only what nobody shows, and engine images live outside it.
- A budget that follows free memory: it changes by the second, and the
  cache would evict at random. The memory-pressure signal already empties
  the unpinned entries when the system asks.
- Keeping the photo's own decode for the cell, so a viewer opens sharp: it
  costs every off-screen cell five times its pixels. The viewer shows the
  cell's decode until its own lands.

### Vector images

`MediaKind.vectorImage` is a resolution-independent still (SVG). It is a kind
of its own, not a still the image decoder sniffs: the host knows the mime
type, and the registry picks a decoder per kind. The pipeline treats it as a
still (one frame, the still budget, a derived preview).

`mpx_svg` decodes it (`SvgDecoder`, which the host registers):

| Step | Where | Rule |
| --- | --- | --- |
| Inflate | worker isolate | Gzipped input (magic `1f 8b`) is inflated up to `maxInflatedBytes`. Past that cap, or with a trailer length that does not match, it is refused, never truncated. The web refuses gzip |
| Sanitize | worker isolate | `SvgSanitizer` **rejects** (never strips) scripts, embedded documents, SMIL animation, event handlers, references out of the document (`href` / `url()` not `#id`; `data:` images only when allowed), importing or animating CSS, and entity declarations (an external document type is let through: nothing fetches it); caps elements, depth and the element count after `<use>` expansion |
| Compile | worker isolate | `vector_graphics_compiler` to its binary form; the worker is ended on cancel and past the time cap |
| Draw | UI isolate, raster thread | The picture drawn to cover the spec (up or down, aspect kept, long edge capped) into one image, which the view places by its own fit as any still: a `StillImagePaintable` in the still tier, tinted at paint for a template spec |

The caps are a host policy value (`SvgLimits`). `standard` is 1 MiB of
input, 4096 px on the long edge, 100 000 elements, depth 100, a `<use>`
expansion of 500 000 elements, 5 s, and no embedded images. Every refusal is
a permanent failure, so the surface keeps its placeholder. Compiled forms
are kept per media key, so another size skips the parse.

SVG described as a plain still reaches it too. The engine's image decoder
reports undecodable data whose head is an SVG document as
`DecodeFailure.unsupported`, and a host registers `SvgDecoder` as the still
kind's fallback. A still is handed to its fallback even when it has a stored
derived preview: a preview stands in for a moving clip's still, but never for
a still's own picture.

Rejected:

- Keeping the vector picture and replaying it at paint. It has no honest
  byte cost, and it replays every path on every frame.
- Stripping what the sanitizer dislikes. A stripped document draws something
  its author never drew.
- Putting the decoder in the core. The compiler would hold every host's
  `xml` back (ADR 0001).
- A widget of its own. The content views draw the kind like any other.

### Unchanged contracts

The fetch contract stands: settle promptly on cancel, report the bytes of a transfer
(received, total) at start and per chunk to every sharer; the binding turns
them into its transfer state (ADR 0010); answer `needsDownload` at once. Amended
2026-11-14: fetched content has a release point (`FetchedContent.release`,
called once by the decoder that took it, or by the pipeline for content no
decode takes), so a fetcher can hand out a leased file or a published
ranged resource (`FetchedRanged`) instead of bytes. The software video
decoder opens a clip from its source in the decode worker
(`VideoSource`: bytes, a file read in place, or a ranged resource read
through the bytes cache's native reader, `mpx_video_open_reader`, blocking
the worker for missing bytes); the UI isolate no longer copies clips. Readiness never
shows a failure stage; the transfer state does, as a retry affordance (ADR
0010). The HW player's textures live outside the CPU texture
pool and its budget (ADR 0004).

## Why

- The emoji and panel traces are presets. Pulling the presets out leaves a core
  any host can use, without renaming its structure.
- A core-owned key breaks the `content_model` coupling without a package of
  its own; taking `content_model` would drag rich text into every media host,
  and sharing `ContentKey` would put chat variants in the portable set.
- Frame textures and the image decoder are small and every decoding host needs
  them; a decoder and its native library change together. Neither split saved
  a host a dependency (ADR 0001).
- The decoders already speak only the core's seams; moving them unchanged keeps
  their tests as the migration's safety net.
- The feed's three gaps belong in the core because list cells, pager pages and
  the viewer all bind through it.

## Rejected

| Alternative | Why not |
| --- | --- |
| Keep `catalog_assets` whole and rename it | Ships the glyph atlas and embeds to every host |
| `content_model` as a portable package | Too much chat domain |
| An identity leaf shared with `content_model` | A package of its own for a key with chat variants |
| Keeping `image_decoder`, `frame_texture` and the native libraries as packages | Publish overhead; no host takes one side without the other |
| Velocity-driven preload class in the core | Feed decision: velocity only stretches cheap stages (ADR 0005) |
| The core depending on `http_bytes_cache` | Pulls networking into the core; hosts with their own fetcher pay for it |
| A plain `mpx_` ABI prefix for every native | Symbols of two packages could collide and would not name their owner |

## Consequences

- Each chat host now passes its presets and budgets explicitly.
- The chat maps `ContentKey` to `MediaKey`; `content_model` takes no mpx
  dependency.
- `mpx_core` is a plugin.
- The glyph atlas needs its own package in the chat repo, depending on the core.
- Native ABI and asset-id renames break any binary built before the move, so
  they happen once, before prebuilts publish (ADR 0009).
- Bindings and the pipeline gain API; tests in the core's contract suites grow
  with them.

## Open in implementation

- Where a default preset table for a host without its own lives, if any
  (`mpx`'s factory is a candidate); the core keeps only the generic
  `AssetPresets.square` and `AssetPresets.media` recipes.

## Provenance

Planning tickets `07`, `08`, `10`, `13`, `18` (no core to cache edge),
`19` (frame quota), `21` (signals source), `23` (local key), `24` (native
names), `27` (folds, core-owned key); research
`07-current-inventory` (package table, edges),
`05-feed-policies.md` §6 (what the core has and lacks). chat_scroll_view ADRs
020, 022, 042, 043.

## Related

ADR 0002 (bytes under the fetch seam through `mpx`), 0005 (feed uses the additions), 0009
(the split during the move).
