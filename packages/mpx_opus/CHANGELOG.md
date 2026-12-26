# Changelog

## Unreleased

- `LibopusCodec`: Ogg/Opus files written from 48 kHz samples of one channel, and
  read back with seek, exact to the sample. Android, iOS, macOS, Windows and
  Linux.
- Crop and join by copying packets, and the waveform of a file. A crop holds up
  to 100 ms of sound that is not played, which a decoder needs before the cut.
- On the web the codec is not available.
