# mpx_cues

Short interface sounds and haptics for Flutter apps. A sound is played under
the sound arbiter of `mpx_core`, so a tick never stops the music or takes the
session from a recording.

> Early: samples play on Windows, Linux and the web (nobody has heard Windows
> or Linux yet); Android, iOS and macOS have no platform side. The API may still
> change before the first release.

## Install

Not published yet. Depend on it from git:

```yaml
dependencies:
  mpx_cues:
    git:
      url: https://github.com/itsezlife/mpx.git
      path: packages/mpx_cues
```

It brings `mpx_core` and nothing else of mpx.

## Usage

```dart
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_cues/mpx_cues.dart';

const sent = SampleSource.asset('assets/sent.wav');

// The platform side. Windows and Linux play into the output of the arbiter's
// hands: `final desktopHands = DesktopSoundHands.open();`.
final hands = PlatformSampleHands.forPlatform(layer: desktopHands?.layer)!;
final haptics = PlatformHapticPlayer.forPlatform()!;

final samples = PolicySamplePlayer(
  arbiter: arbiter, // the app's one SoundArbiter
  hands: hands,
  policy: SamplePolicies.of(SoundPlatform.desktop),
);

await samples.load(sent); // after the first frame, not before it
samples.play(sent, volume: 0.6);
haptics.play(HapticKind.light);

// A tone the user is choosing: heard with the ringer off as well.
const tone = SampleSource.file('/path/to/tone.wav');
await samples.load(tone);
final preview = samples.play(tone, use: SampleUse.askedFor);
preview.stop(); // another row was tapped
```

## Features

- Samples from an asset or a file. The app brings them; the package has none.
- A failure never reaches the caller: a sample that is missing, not loaded yet
  or not allowed now makes no sound, and `MpxDiagnostics` says why.
- Who wins over what is the arbiter's table; how many samples sound at once
  and what the ringer silences is the `SamplePolicy`. Both are plain values
  with a preset per platform.
- Samples are opened again after the platform's sound service was lost.
- Windows and Linux: WAV, MP3 and FLAC, and Ogg/Opus where a codec is given,
  mixed into the one output everything else of the app plays through.
- Web: what the browser reads, on one `AudioContext` that wakes with the first
  touch of the page. Before it a sample is silent. A file is a `blob:` URL there.
- Another output takes one class: `DecodedSampleHands` reads the files and works
  through a `SampleOutput`.
- Eleven haptic kinds, which play whatever the arbiter says to the sound.
- No on and off switch: an app gates its own calls.
- `testing.dart` has a fake and a contract suite for each seam.

## Docs

- [Spec](../../docs/spec.md)
- [Cues and haptics (ADR 0018)](../../docs/adr/0018-cues-and-haptics.md)
- [The sound arbiter (ADR 0015)](../../docs/adr/0015-sound-arbiter.md)
