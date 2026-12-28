# Changelog

## Unreleased

- `FakeSampleOutput` and `SampleOutputContract` in `testing.dart`.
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
  Windows, Linux, macOS and Safari have a player that does nothing.
- `HapticPlayer.playPattern` with a `HapticPattern`: lengths on and off, a
  strength where the device has one, and the kind to feel where patterns are not
  taken (`patternSupport`). Timed on Android and, by the new `WebHapticPlayer`, in
  browsers that vibrate; the nearest kind on iOS. Each platform's mapping can be
  replaced. A player of your own implements both members.
- `HapticPolicy` and `PolicyHapticPlayer`: no haptic while the microphone records
  on iOS. `PlatformHapticPlayer.forPlatform(arbiter:)` follows it.
- `SampleOutput.release` gives back what a sample holds on the platform.
- Samples on Android: `SampleOutput.pooled` with an `AndroidSampleSetup`, the
  system's pool for short ones and a player for longer ones, each use on a volume
  of its own. No audio focus. `AndroidDeviceRinger` tells the ringer and Do Not
  Disturb; `DecodedSampleHands(ringer:)` takes any `DeviceRinger`.
- `SampleHands.play` and `SampleOutput.play` are told the `SampleUse`.
- Haptics on Android: `AndroidHapticPlayer`, a replaceable figure per kind on
  each of the device's tiers. The package declares the `VIBRATE` permission.
  `PlatformHapticPlayer.forPlatform` never gives null.
- A fake and a contract suite for each seam in `testing.dart`.
