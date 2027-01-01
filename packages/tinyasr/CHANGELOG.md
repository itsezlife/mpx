# Changelog

## Unreleased

- The native library for Android, iOS, macOS, Windows and Linux, built in by a
  hook: a prebuilt checked by its hash, or compiled from the sources in the
  package. An app without it builds and runs.
- The web: a module with one thread as an asset, and one with threads that
  `dart run tinyasr:web_threads` fetches for a host to serve.
- `TinyasrLibrary.availability`: whether the library is there, and its version.
