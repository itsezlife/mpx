# tinyasr

An unofficial client of [tinyasr](https://github.com/dkaraush/tinyasr), a speech
recognition library that runs on the device: sound stays there and no network is
needed. This package is not made or endorsed by the library's authors.

It depends on no other package of this repository. It delivers the library on
every platform and gives its whole API in Dart.

## Install

Not published yet. Depend on it from git:

```yaml
dependencies:
  tinyasr:
    git:
      url: https://github.com/itsezlife/mpx.git
      path: packages/tinyasr
```

Nothing else has to be installed. The package holds no speech models: an app
downloads the ones it needs.

## Usage

`TinyasrRecognizer` does the work in an isolate, in a page in a worker, so the
interface is never held:

```dart
import 'package:tinyasr/tinyasr.dart';

final recognizer = TinyasrRecognizer(threads: 2);
if (await recognizer.availability() case TinyasrUnavailable(:final reason)) {
  print('no recognition here: $reason');
  return;
}
final models = await recognizer.loadModels(
  recognizer: const TinyasrModelData.file('/models/en-ru-uk.tzf'),
  voiceDetector: const TinyasrModelData.file('/models/silero_vad.onnx'),
);

// A recording, as a stream of samples: mono, 16 kHz, -1 to 1.
final run = models.startFile(language: 'ru', sound: samples);
await for (final event in run.events) {
  switch (event) {
    case TinyasrCommitted(:final words):
      print(TinyasrWord.textOf(words));
    case TinyasrFailed(:final reason):
      print('failed: $reason');
    default:
  }
}

// Live.
final live = models.startLive(language: 'ru');
live.events.listen(print);
live.add(block); // as often as the microphone gives one
live.finish();

await recognizer.close();
```

- **Live runs come first**; file runs go one after another in what time is left.
  Both may be open on the same models.
- `run.cancel()` takes effect after the step that runs, about a second of sound,
  and completes when the next run can start.
- A run has one language. `loadIdentifier` loads the model that tells which one
  is spoken, or how likely each is.
- A short word at the very start of a sound may be lost: a quarter of a second of
  silence before it brings it back.
- A damaged model file can end the process: check a download by its hash before
  it is loaded.

### The library itself

`TinyasrLibrary` is the C API call for call. Every call works in the isolate it
is made in and returns when it is done, which takes up to seconds: for code that
has an isolate of its own. Models refuse to close while a session or a file of
theirs is open, and an argument the library could not survive is an
`ArgumentError` before it gets there. `TinyasrCpu` tells the speeds of a phone's
cores and holds a call to some of them.

### Tests

`package:tinyasr/testing.dart` has `FakeTinyasr`, a recogniser with a made-up
library and the real order of work, and `TinyasrRecognizerContract`.

## The native library

The build hook puts it into the app. It takes the first of these that works:

1. **From source**, when the app asks for it in its `pubspec.yaml`:

   ```yaml
   hooks:
     user_defines:
       tinyasr:
         build_from_source: true
   ```

2. **Prebuilt**: the file `native/prebuilts.json` names for the target, from a
   release of this repository. It is checked against its size and SHA-256 before
   use and downloaded once. A file that does not match is refused.
3. **From source** again, when the machine has what it takes:
   [Rust](https://rustup.rs) with the target added (`rustup target add ...`),
   for Android the NDK, for iOS and macOS a Mac.
4. **Nothing**, with a warning in the build's log. The app builds and runs, and
   `TinyasrLibrary.availability` says that the library is missing. The build
   remembers this outcome; `flutter clean` makes it try again.

What it adds to an app, for each architecture:

| Target | Library | Compressed |
| --- | --- | --- |
| Android arm64-v8a | 1.0 MB | 531 KB |
| Android armeabi-v7a | 721 KB | 452 KB |
| Android x86_64 | 1.4 MB | 666 KB |
| iOS arm64 | 943 KB | 485 KB |
| macOS arm64 | 950 KB | 501 KB |
| macOS x86_64 | 1.3 MB | 633 KB |
| Linux x86_64 | 1.4 MB | 658 KB |
| Linux arm64 | 988 KB | 524 KB |
| Windows x86_64 | 1.3 MB | 642 KB |
| Web | 822 KB | 288 KB |
| Web with threads | 879 KB | 295 KB |

The iOS simulator is there on both kinds of Mac. Linux needs glibc 2.34 or
newer. 32-bit x86 and Windows on ARM have no library.

## The web

The same API, with these differences:

- **With one thread there is nothing to set up**: a Flutter web build has the
  files among its assets. Another host names their addresses in
  `TinyasrWebFiles`.
- A model comes as bytes, or to a recogniser as a file with the `blob:` address of
  a `Blob`, which spares a copy.
- What would end the process of an app is a `TinyasrException` of
  `TinyasrFault.crashed`, and a new recogniser is needed.

Threads make a recording up to twice as fast. They are used only when the host
does all of this:

- It serves the page **and** the files of this package with
  `Cross-Origin-Opener-Policy: same-origin` and
  `Cross-Origin-Embedder-Policy: require-corp`.
- It serves the module with threads from its own origin. Fetch it, checked by its
  hash like the libraries, and fetch it again after each update of this package:

  ```sh
  dart run tinyasr:web_threads web/
  ```

Otherwise there is one thread, and `oneThreadBecause` says why: also when the
module is of another version of this package.

A browser needs WebAssembly SIMD, and a content security policy has to allow
`'wasm-unsafe-eval'` and workers from `'self'`.

## Tests with models

The tests of recognition itself are skipped without models:

```sh
dart tool/fetch_models.dart <folder>
export TINYASR_TEST_MODELS=<folder>
dart test test/library test/recognizer
dart test --platform chrome test/web_test.dart
dart test test/web_threads_test.dart   # after native/tool/build_web.sh
```

## A new version of the library

The sources are in `native/third_party/tinyasr`, copied unchanged from
[a fork](https://github.com/itsezlife/tinyasr) at the commit in its `COMMIT`
file. The fork is upstream with fixes, each a commit of its own.

1. Set the commit in `native/tool/vendor.sh` and run it.
2. Write the new hash of the sources (`dart native/tool/source_hash.dart`) to
   `lib/src/web/tinyasr_web_build.dart`. By it a page knows an old module.
3. Push. The *tinyasr library* workflow runs the library's tests, builds every
   target and compares what each exports with the headers. When it says that
   `lib/assets/tinyasr.wasm` is another, commit its `tinyasr-wasm` artifact.
4. From a green run, publish its `tinyasr-release` artifact and write the
   manifest, where `<sha7>` is the commit the run built:

   ```sh
   gh run download <run> -n tinyasr-release -D release
   gh release create tinyasr-<sha7> --target <sha> release/*
   dart native/tool/assemble_manifest.dart release --require-all \
     --base-url https://github.com/itsezlife/mpx/releases/download/tinyasr-<sha7>/
   ```

5. Commit `native/prebuilts.json`. Until then an app without Rust has no library:
   the manifest counts only for the sources it was built from.

## Licensing

tinyasr is under the Apache License 2.0, its model files too. The licence and the
notices of what the models are made with are in this package's `LICENSE`, so
Flutter's licence page shows them.

## Docs

- [The client (ADR 0019)](../../docs/adr/0019-tinyasr-client.md)
