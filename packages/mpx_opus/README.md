# mpx_opus

An Ogg/Opus codec for `mpx_core` over libopus: it writes voice recordings and
reads them back, the same on every platform, through a library a build hook
makes.

> Early: the API may still change before the first release.

## Install

Not published yet. Depend on it from git:

```yaml
dependencies:
  mpx_opus:
    git:
      url: https://github.com/itsezlife/mpx.git
      path: packages/mpx_opus
```

The hook compiles C sources that come with the package, so the app's own build
tools are all it needs: Xcode for iOS and macOS, the NDK for Android, the
Visual Studio C++ tools on Windows, clang or gcc on Linux. The first build of a
target takes about ten seconds.

## Usage

```dart
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/mpx_opus.dart';

final OggOpusCodec codec = LibopusCodec();

// Write: samples at 48 kHz, one channel, blocks of any size.
final encoder = await codec.startEncoder(const OggOpusSettings(bitrate: 32000));
sink.add(await encoder.add(block));
sink.add(await encoder.flush()); // at a pause: the file so far plays
sink.add(await encoder.finish());

// Read, from any sample.
final decoder = await codec.openDecoder(bytes);
await decoder.seek(decoder.length ~/ 2);
final samples = await decoder.read(4800);
await decoder.close();
```

Construct it where the app is put together and hand it, as `OggOpusCodec`, to
the recorder and the player.

```dart
// Edit whole files.
final part = await codec.crop(bytes, start: 0, end: OggOpusCodec.sampleRate);
final whole = await codec.join([part, other]);
final waveform = await codec.waveformOf(whole);
```

## Features

- Files as long as what was recorded, to the sample, with no gap at a pause.
- Bitrate, tuning (voice or audio) and the length of a page are settings.
- Seek to the exact sample; mono and stereo files, with more channels mixed
  down to two. Silence stands in for a damaged stretch, so the rest stays in
  its place.
- Crop and join copy the packets and never encode again. A crop is exact to the
  sample; a join falls between packets. Files other applications wrote are read
  and cut too, damaged ones among them.
- The waveform of a file, as the recorder makes it from the microphone.
- Long stretches, crops, joins and waveforms are done on another isolate.
- Not yet: the web (`isAvailable` is false).

## Size

What the library adds to an app, for each architecture:

| Target | Library | Compressed |
| --- | --- | --- |
| Android arm64-v8a | 417 KB | 261 KB |
| Android armeabi-v7a | 375 KB | 231 KB |
| Android x86_64 | 476 KB | 274 KB |
| iOS arm64 | 500 KB | 252 KB |
| macOS arm64 | 530 KB | 281 KB |

Windows and Linux are not measured yet.

## Licensing

The library holds libopus 1.6.1, libogg 1.3.6 and opusfile 0.12, unchanged, all
under three-clause BSD licences; Opus has royalty-free patent grants. An app
that ships it must carry their notices: they are in this package's `LICENSE`, so
Flutter's licence page shows them. `native/tool/vendor.sh` fetches the sources
again.

## Docs

- [Spec](../../docs/spec.md)
- [Voice recording (ADR 0017)](../../docs/adr/0017-voice-recording.md)
