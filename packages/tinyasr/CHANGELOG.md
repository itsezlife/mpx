# Changelog

## Unreleased

- The native library for Android, iOS, macOS, Windows and Linux, built in by a
  hook: a prebuilt checked by its hash, or compiled from the sources in the
  package. An app without it builds and runs.
- The web: a module with one thread as an asset, and one with threads that
  `dart run tinyasr:web_threads` fetches for a host to serve.
- `TinyasrLibrary.availability`: whether the library is there, and its version.
  `TinyasrUnavailable.mayOpenLater` tells a library that did not open this time
  from none at all.
- The library's whole API in Dart, synchronous: live sessions, files,
  paragraphs, context, and the identifier of a language. Models cannot go while
  a run uses them, and arguments the library would not survive are refused
  first.
- `TinyasrCpu`: the speeds of a phone's cores, and a call held to some of them.
- The same API in a browser over the WebAssembly module. In a worker of a page
  its server isolates it has threads; a module of another version is noticed.
- `TinyasrRecognizer`: recognition in an isolate or a worker, with live runs,
  file runs, the language that is spoken or the share of each, and a cancel
  between two steps.
- `testing.dart`: `FakeTinyasr` and the contract suite of a recogniser.
