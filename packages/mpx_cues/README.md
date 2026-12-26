# mpx_cues

Short interface sounds and haptics for Flutter apps. A sound is played under
the sound arbiter of `mpx_core`, so a tick never stops the music or takes the
session from a recording.

> Early: nobody has heard Android, Windows or Linux yet, or judged the haptics by
> feel. The API may still change before the first release.

## Install

Not published yet. Depend on it from git:

```yaml
dependencies:
  mpx_cues:
    git:
      url: https://github.com/itsezlife/mpx.git
      path: packages/mpx_cues
```

It brings `mpx_core` and nothing else of mpx. On Android it adds the
`VIBRATE` permission, which nobody is asked for.

## Usage

```dart
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_cues/mpx_cues.dart';

const sent = SampleSource.asset('assets/sent.wav');

// The platform side. The phones, macOS and the web need nothing; Windows and Linux
// play into the output of the arbiter's hands:
// `final desktopHands = DesktopSoundHands.open();`.
final hands = PlatformSampleHands.forPlatform(layer: desktopHands?.layer)!;
final haptics = PlatformHapticPlayer.forPlatform(arbiter: arbiter);

final samples = PolicySamplePlayer(
  arbiter: arbiter, // the app's one SoundArbiter
  hands: hands,
  policy: SamplePolicies.of(SoundPlatform.desktop),
);

await samples.load(sent); // after the first frame, not before it
samples.play(sent, volume: 0.6);
haptics.play(HapticKind.light);
haptics.playPattern(
  const HapticPattern([
    HapticSegment.on(Duration(milliseconds: 200)),
    HapticSegment.off(Duration(milliseconds: 100)),
    HapticSegment.on(Duration(milliseconds: 200), strength: 0.5),
  ], nearest: HapticKind.notification), // felt where patterns are not taken
);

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
- iOS and macOS: what the system reads, on players made ready ahead. The app's
  audio session is never touched: at rest the arbiter's resting state lets a
  sample sound, beside other apps.
- Android: what the system reads, short samples in its low-latency pool, a
  longer one on a player of its own. No audio focus is asked. A tick follows the
  system's volume, a notice that of notifications, a tone asked for that of
  alarms, so the ringer does not silence it; `AndroidSampleSetup` changes any.
- What silences a sample on Android is a value: `SamplePolicies.android` wants
  the ringer on and no Do Not Disturb.
- Windows and Linux: WAV, MP3 and FLAC, and Ogg/Opus where a codec is given,
  mixed into the one output everything else of the app plays through.
- Web: what the browser reads, on one `AudioContext` that wakes with the first
  touch of the page. Before it a sample is silent. A file is a `blob:` URL there.
- Another output takes one class: `DecodedSampleHands` reads the files and works
  through a `SampleOutput`, under a `DeviceRinger` where there is one.
- Eleven haptic kinds, which play whatever the arbiter says to the sound. On iOS
  they are the system's own; `AppleHapticPlayer(figureOf:)` gives a kind another
  figure.
- On Android each kind has a figure for tuned primitives, for the system's own
  effects, for a waveform and for a plain pulse, and the device plays the best it
  can. `AndroidHapticPlayer(figureOf:, highest:)` changes a figure or keeps to a
  lower tier. Nothing trembles with the system's touch feedback off.
- On iOS no haptic plays while the microphone records, a value of `HapticPolicy`.
  The system says the same of the session of a recording, so a host that turns
  the value off needs a session that allows them as well.
- Patterns of your own (`HapticPattern`), once each. `patternSupport` tells what
  becomes of them:

  | | A pattern | Replaced with |
  | --- | --- | --- |
  | Android | As timed; strengths from Android 8 on, where the motor has them | `AndroidHapticPlayer(waveformOf:)` |
  | iOS | The kind `nearest` to it: the system's generators hold no vibration | `AppleHapticPlayer(patternFigureOf:)` |
  | Web | As timed, without strengths, once the page was touched; nothing in Safari | `WebHapticPlayer.open(patternOf:, lengthsOf:)` |
  | macOS, Windows, Linux | Nothing | |

- The eleven kinds are silent on the web unless `lengthsOf:` gives them lengths.
- No on and off switch: an app gates its own calls.
- `testing.dart` has a fake and a contract suite for each seam.

## Feel the haptics

The example plays every pattern and kind in turn and says on the screen which
one comes:

```shell
cd example
flutter run --profile --dart-define=HAPTICS_BY_HAND=true \
  -t integration_test/haptics_by_hand_test.dart -d <device>
```

## Docs

- [Spec](../../docs/spec.md)
- [Cues and haptics (ADR 0018)](../../docs/adr/0018-cues-and-haptics.md)
- [The sound arbiter (ADR 0015)](../../docs/adr/0015-sound-arbiter.md)
