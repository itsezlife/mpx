# Changelog

## Unreleased

- `SamplePlayer`: short sounds from an asset or a file, each a passing claim
  with the app's `SoundArbiter`. `PolicySamplePlayer` follows a replaceable
  `SamplePolicy` (voices at once, what the ringer and the quiet mode silence)
  and works through `SampleHands`, the platform side. A play may be marked as
  asked for by the user, which the ringer does not silence.
- `HapticPlayer` with the eleven `HapticKind`s and a prepare hint.
- Samples on Windows, Linux and the web: `PlatformSampleHands.forPlatform`, or
  `DecodedSampleHands` over a `SampleOutput` for other than the defaults.
  Windows and Linux mix them into the app's `SoundDeviceLayer`, not heard yet;
  the web plays them on one `AudioContext` once the page was touched.
- Samples on iOS and macOS: `SampleOutput.prepared`, a system player per voice.
  They never set the audio session.
- Haptics on iOS: `AppleHapticPlayer`, with a replaceable figure per kind.
  Windows, Linux, macOS and the web have a player that does nothing.
- `HapticPolicy` and `PolicyHapticPlayer`: no haptic while the microphone records
  on iOS. `PlatformHapticPlayer.forPlatform(arbiter:)` follows it.
- `SampleOutput.release` gives back what a sample holds on the platform.
- A fake and a contract suite for each seam in `testing.dart`. No Android
  side yet.
