# Changelog

## Unreleased

- `SamplePlayer`: short sounds from an asset or a file, each a passing claim
  with the app's `SoundArbiter`. `PolicySamplePlayer` follows a replaceable
  `SamplePolicy` (voices at once, what the ringer and the quiet mode silence)
  and works through `SampleHands`, the platform side. A play may be marked as
  asked for by the user, which the ringer does not silence.
- `HapticPlayer` with the eleven `HapticKind`s and a prepare hint.
- A fake and a contract suite for each seam in `testing.dart`. No platform
  side yet.
