# AGENTS.md

Orientation for agents in **mpx**, a portable media monorepo for Flutter: a
bytes cache, a media core, decoders, a player, optional UI and capture, and a
composition root. Read this first; the decisions live behind the pointers.

## Commands

Run the gates per package, from the package directory. They are the only
checks (CI runs the same, `.github/workflows/check.yml`):

```shell
flutter test --concurrency 40   # `dart test` for pure-Dart packages (http_bytes_cache, tinyasr)
dart analyze --fatal-infos
find lib test -name "*.dart" ! -name "*.*.dart" -print0 \
  | xargs -0 dart format --set-exit-if-changed --line-length 80 -o none
```

The repo is one **pub workspace**: one `pubspec.lock` at the root, resolved
with `flutter pub get` there. A new package is appended to the root
`workspace:` list (literal paths). melos (config in the root pubspec) is for
versioning and publishing only.

Each package has one test entrypoint, `test/unit_test.dart`. It imports every
`*_test.dart` and calls each `main` inside a group of its own, in one process.
A new test file is added there; a test restores any global state it changes.
`mpx_core` has a second one for what needs a browser, `test/web_test.dart`
(`flutter test --platform chrome test/web_test.dart`), and so have `mpx_opus`,
`mpx_cues`, `mpx_player`, `mpx_capture` and `mpx_speech`. The Chrome of `mpx_cues` and `mpx_player` has to let a page sound
untouched: run it with `CHROME_EXECUTABLE=$PWD/tool/chrome.sh`.
`mpx_player`'s `test/web_untouched_test.dart` runs without it.

## Packages

| Package | Role | ADR |
| --- | --- | --- |
| `packages/http_bytes_cache` | HTTP bytes cache: resolve ladder, middlewares, disk store, ranged resources; a hook-built C native reader | [0002](docs/adr/0002-bytes-cache.md) |
| `packages/mpx_core` | Plugin: media identity, asset cache and pipeline, clock, budgets, texture hosts, image decoder; the sound arbiter, its hands on the iOS audio session and Android's audio focus, and the desktop's sound device layer (miniaudio vendored in `native/device/third_party`, refreshed by `native/device/tool/vendor.sh`, never edited; a build hook compiles it for Windows and Linux, here also for macOS); the seams of speech: recognisers, models, a clip's sound; the languages of the user's keyboards, with a reader per platform | [0003](docs/adr/0003-media-core-and-decoders.md), [0020](docs/adr/0020-speech.md) |
| `packages/mpx_lottie` | Vector animation decoder + native library (build hook) | [0003](docs/adr/0003-media-core-and-decoders.md) |
| `packages/mpx_video_decoder` | Software video decoder for silent loops + native library | [0003](docs/adr/0003-media-core-and-decoders.md) |
| `packages/mpx_opus` | Ogg/Opus codec behind the core's `OggOpusCodec` seam: libopus, libogg and opusfile vendored in `native/third_party` (refreshed by `native/tool/vendor.sh`, never edited), compiled by the build hook; the web's `lib/assets/mpx_opus.wasm` is the artifact of the *Opus for the web* workflow, never a local build | [0017](docs/adr/0017-voice-recording.md) |
| `packages/mpx_cues` | Optional plugin: short samples and haptics; the sample player asks the core's `SoundArbiter` for each play and works through `SampleHands` (iOS and macOS on the system's players in `darwin/`, Android on its pool and players in `android/`, Windows and Linux into the core's device layer, the web on one `AudioContext`); no asset, no switch, no session call | [0018](docs/adr/0018-cues-and-haptics.md) |
| `packages/mpx_svg` | SVG decoder: sanitizer and limits for untrusted SVG, compile off the UI isolate, raster at the spec | [0003](docs/adr/0003-media-core-and-decoders.md) |
| `packages/mpx_player` | Plugin: player pool, leases, audio owner, feed modes; the shared player of voices, round videos and music (two slots, policy presets, table test); the PCM path (iOS, macOS, Windows, Linux) in `native/pcm`, compiled by the build hook, with the speech stretch vendored in `native/pcm/third_party` (refreshed by `native/pcm/tool/vendor.sh`, never edited); on the web the page's own media elements; the now-playing surfaces, of which Windows has a native side in `native/now_playing/windows` (build hook) and Linux speaks to the session bus from Dart; the sound of a clip as samples, through the system's decoder, in `native/clip_sound` (build hook; no Linux) | [0004](docs/adr/0004-player.md), [0005](docs/adr/0005-feed.md), [0016](docs/adr/0016-audio-playback.md), [0020](docs/adr/0020-speech.md) |
| `packages/mpx_ui` | Optional: fullscreen viewer, feed widgets, library grid, the picker with its editor, file browser | [0006](docs/adr/0006-viewer.md), [0011](docs/adr/0011-library-and-picking.md), [0014](docs/adr/0014-file-browser.md) |
| `packages/mpx_editor` | Optional: photo and video editor: headless tools over the core's edit recipe, render, session, the edit surface with scenarios and tool policy, the preset look | [0014](docs/adr/0014-media-editor.md) |
| `packages/mpx_segmentation` | Optional plugin: the subjects of a still over the system's models (the core's `SubjectSegmenter`) | [0014](docs/adr/0014-media-editor.md) |
| `packages/mpx_library` | Optional plugin: device media library, file intake, file sources, recent files, library keys and fetcher | [0011](docs/adr/0011-library-and-picking.md), [0014](docs/adr/0014-file-browser.md) |
| `packages/mpx_capture` | Optional plugin: compression, still preparation, camera session, round video, voice; a capture hand per platform that sets nothing of the app's sound | [0007](docs/adr/0007-capture.md), [0011](docs/adr/0011-library-and-picking.md), [0017](docs/adr/0017-voice-recording.md), [0020](docs/adr/0020-speech.md) |
| `packages/mpx_transfer` | Optional plugin: transfer jobs (uploads, tracked downloads), their state and query on the `Transfers` facade, the OS envelope seam | [0012](docs/adr/0012-transfers-and-publish-jobs.md) |
| `packages/mpx_speech` | Optional: the core's seams of speech on the device, whole in `DeviceSpeech` with its `DeviceSpeechPolicy`. Under it the models (source with a pinned list, storage per platform, store), the language rules, the resamplers, and the engine's owner (`SpeechEngine`: turns, one recogniser in memory, a resource policy per platform), and over it the recognisers of recordings (`DeviceClipRecogniser`) and of live speech (`DeviceRecordRecogniser`, its rules in `LiveSpeechPolicy`). The pinned list is made by `tool/pin_models.dart`, never edited | [0020](docs/adr/0020-speech.md) |
| `packages/tinyasr` | Pure Dart, depends on no package here: an unofficial client of the tinyasr speech recognition library. The library's sources in `native/third_party` (refreshed by `native/tool/vendor.sh`, never edited), a wrapper crate and a build hook that takes a prebuilt or compiles; `lib/assets/tinyasr.wasm` is the artifact of the *tinyasr library* workflow, never a local build. `TinyasrLibrary` is the C API over one seam (`TinyasrBinding`), `TinyasrRecognizer` the engine in an isolate or a worker: after a change to what it runs, `tool/build_worker.sh`. Tests with models: `tool/fetch_models.dart`, `TINYASR_TEST_MODELS`. `example/` is a bench | [0019](docs/adr/0019-tinyasr-client.md) |
| `packages/mpx` | Plugin: composition root, fetch adapter, device signals | [0001](docs/adr/0001-package-topology.md) |

Dependency direction (arrows point at the dependency; ADR 0001):

```
mpx_lottie, mpx_video_decoder, mpx_svg -> mpx_core
mpx_opus                      -> mpx_core
mpx_cues                      -> mpx_core
mpx_player                    -> mpx_core, http_bytes_cache
mpx_library                   -> mpx_core
mpx_editor                    -> mpx_core
mpx_segmentation              -> mpx_core
mpx_speech                    -> mpx_core, tinyasr
mpx_ui                        -> mpx_player, mpx_core, mpx_library, mpx_editor
mpx_capture, mpx              -> mpx_core, http_bytes_cache
mpx_transfer                  -> mpx_core, http_bytes_cache
tinyasr                       -> nothing here
```

## Rules held by convention

There are no workspace lints; review holds these:

- Edges exactly as above. `mpx_core` and `http_bytes_cache` never depend on
  each other; `mpx` never depends on the decoders (`mpx_svg` included), `mpx_opus`, `mpx_cues`, the player, the UI,
  the editor, segmentation, speech, the library, capture or transfer. Optional packages meet at
  seams in `mpx_core` (`MediaPreparation`, `TrackedTransfers`), never through an edge
  between them (`mpx_ui -> mpx_library` and `mpx_ui -> mpx_editor` are the two
  exceptions).
- No package re-exports another package's API, `mpx` included.
- Fakes and contract suites only from each package's `lib/testing.dart`; every
  new seam gets a fake, and a contract suite when it has more than one
  implementer. The native side of a channel is no seam: what stands in for it
  stays in the tests of the package that owns the channel.
- Media is keyed by `MediaKey`, never by URL.
- `mpx_editor` is layered by folder: an engine folder (`crop`, `adjust`,
  `paint`, `entities`, `cutout`, `video`) imports no sibling and no widgets
  (`test/package_structure_test.dart`). A new export goes into its folder's
  library (`src/crop/crop.dart`), a new test into its folder's suite
  (`test/crop/crop_suite.dart`). Its text root is `EditorTextRoot`, checked
  with `EditorTextCheck`. An engine worked by hand meets `CanvasTool`
  (`src/canvas`, under the engines); its view is in `src/render`.
- Text in `mpx_ui` sits under a text root: every route, overlay and popup it
  pushes, and its own surfaces, start from `MpxTextRoot` (the pusher's
  `DefaultTextStyle`, or the theme's body style when that is a fallback);
  token styles merge over it (`DefaultTextStyle.merge`), never replace it.
  Surface tests run under `unthemedHost` and call `expectThemedText`.
- Native names start with `mpx_` / `dev.mpx.` / `MPX_` plus the owning
  component; the bytes cache's native reader uses `http_bytes_cache_*` /
  `hbc_*` (ADR 0009), and `tinyasr` the library's own names (`tinyasr_*`,
  `tinylid_*`).
- Public API has dartdoc in glossary terms and roles. No product screens and
  no names, file names or line numbers of the clients behaviour was taken
  from in code, tests, READMEs or CHANGELOGs (ADRs may cite them).
- pubspec `description`: one plain sentence, 60 to 180 characters. README:
  what it is, install, a minimal usage example, features, doc links.
  CHANGELOG: short user-facing entries per version.

## Docs

| What | Where |
| --- | --- |
| The whole system on one page, build order | [docs/spec.md](docs/spec.md) |
| Decisions (topology, bytes cache, core, player, feed, viewer, capture, publishing, migration, loading stages, library and picking, transfers and publish jobs, diagnostics events, file browser, media editor; proposed: sound arbiter, audio playback, voice recording, cues and haptics, speech) | [docs/adr/](docs/adr/) |

Read the ADR for the package you touch before changing its shape. A decision
that changes an ADR updates that ADR in the same change.

## Git

`main` is the integration branch. Commit with clear messages; the maintainer
pushes.
