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
- `PlatformHapticPlayer.forPlatform`: a player that does nothing on Windows,
  Linux and the web.
- A fake and a contract suite for each seam in `testing.dart`. No Android, iOS
  or macOS side yet.
