# mpx

Portable media for Flutter apps: an HTTP bytes cache, a media core with an
asset pipeline and decoders, a hardware video player, an optional viewer and
capture, and a composition root that wires them.

Work in progress: the packages are being filled ticket by ticket. Nothing is
published yet.

## Packages

| Package | What it is |
| --- | --- |
| [`http_bytes_cache`](packages/http_bytes_cache) | Durable HTTP bytes cache, pure Dart |
| [`mpx_core`](packages/mpx_core) | Media identity, asset cache, decode pipeline, texture hosts |
| [`mpx_lottie`](packages/mpx_lottie) | Vector animation decoder |
| [`mpx_video_decoder`](packages/mpx_video_decoder) | Software decoder for silent video loops |
| [`mpx_opus`](packages/mpx_opus) | Optional Ogg/Opus codec for voice recordings |
| [`mpx_cues`](packages/mpx_cues) | Optional short interface sounds and haptics |
| [`mpx_player`](packages/mpx_player) | Hardware video player and feed playback |
| [`mpx_ui`](packages/mpx_ui) | Optional fullscreen viewer, feed widgets, library picker and file browser |
| [`mpx_editor`](packages/mpx_editor) | Optional photo and video editor |
| [`mpx_segmentation`](packages/mpx_segmentation) | Optional subject segmentation of stills |
| [`mpx_library`](packages/mpx_library) | Optional device media library, file intake, file sources and media saver |
| [`mpx_capture`](packages/mpx_capture) | Optional compression and round video |
| [`mpx_speech`](packages/mpx_speech) | Optional speech written down on the device: its models and its languages |
| [`tinyasr`](packages/tinyasr) | Optional speech recognition on the device, usable alone |
| [`mpx`](packages/mpx) | Composition root |

Not there on Windows and Linux: `mpx_player` and `mpx_capture` have no native
part for them, so no video plays, is compressed or is edited. Photos are edited
everywhere.

## Docs

- [Spec](docs/spec.md)
- [Architecture decisions](docs/adr/)
