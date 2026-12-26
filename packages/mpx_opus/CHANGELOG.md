# Changelog

## Unreleased

- `LibopusCodec`: Ogg/Opus files written from 48 kHz samples of one channel, and
  read back with seek, exact to the sample. Android, iOS, macOS, Windows and
  Linux.
- The waveform of a file, crop and join are not there yet and fail with
  `OggOpusFailed.unsupported`; on the web the codec is not available.
