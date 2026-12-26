# Files other applications recorded

Put a file here with a sidecar of the same name and `conformance_test.dart`
reads it with the rest; nothing else has to change. A directory outside the
repository works too: `MPX_OPUS_REFERENCE_FILES=<path> flutter test
test/conformance_test.dart`. Name a file by what it is (`android-paused.ogg`),
not by the application.

`<name>.json`, beside `<name>.ogg`:

| Key | What | Without it |
| --- | --- | --- |
| `durationMs` | How long the file is, as the application says | required |
| `toleranceMs` | How far from it the read length may be | 1; 1000 for an application that counts whole seconds |
| `waveform` | The packed waveform the application stored, base64 | the waveform is not compared |
| `peakTolerance` | How far one peak may be from ours, 0 to 31 | 3 |
| `isWaveformBroken` | The application stored a waveform with a fault, zeros between the peaks for one: it is read as it came and not compared with the sound | false |

Wanted from each application: a plain recording, one paused and resumed, and
one trimmed.
