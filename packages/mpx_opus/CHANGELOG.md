# Changelog

## Unreleased

- `LibopusCodec`: Ogg/Opus files written from 48 kHz samples of one channel, and
  read back with seek, exact to the sample. Android, iOS, macOS, Windows and
  Linux.
- `LibopusCodec` opens a file for native code to read (`NativeSoundFiles`),
  held whole or read as its bytes arrive.
- Crop and join by copying packets, and the waveform of a file. A crop holds up
  to 100 ms of sound that is not played, which a decoder needs before the cut.
- The web: the same library as WASM in a worker. `LibopusWebFiles` names the two
  files when a host serves them itself. Needs Flutter 3.41.
