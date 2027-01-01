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

```dart
import 'package:tinyasr/tinyasr.dart';

final library = await TinyasrLibrary.open();
final models = library.loadModels(
  recognizer: const TinyasrModelData.file('/models/en-ru-uk.tzf'),
  voiceDetector: const TinyasrModelData.file('/models/silero_vad.onnx'),
);

// A recording: push what there is, take the pieces that are ready.
final file = models.startFile(language: 'ru')
  ..push(samples) // mono, 16 kHz, -1 to 1
  ..finish();
for (var words = file.next(); words != null; words = file.next()) {
  print(TinyasrWord.textOf(words));
}
file.close();
models.close();
```

- `TinyasrLibrary.availability` says whether the library is there.
- `models.startSession` is for live speech: each `push` gives what changed, as
  `TinyasrTextEvent`s.
- `library.loadIdentifier` loads the model that tells which language is spoken.
- **Every call works in the isolate it is made in and returns when it is done**,
  which takes up to seconds. Call it from an isolate of yours.
- An object is closed by `close()`. Models refuse to close while a session or a
  file of theirs is open.
- What the library refuses is a `TinyasrException` with the reason; an argument
  it could not survive is an `ArgumentError` before it gets there.
- A damaged model file can end the process: check a download by its hash before
  it is loaded.
- `TinyasrCpu.holding` keeps a call to some of a phone's cores.

On the web the client does not load the module yet.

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

- **One thread.** `tinyasr.wasm` is an asset of this package in web builds and
  needs no setup.
- **Threads.** They need a page the server isolates (`Cross-Origin-Opener-Policy:
  same-origin` and `Cross-Origin-Embedder-Policy: require-corp`), so this module
  is a file the host serves. Fetch it, checked by its hash like the libraries,
  and fetch it again after each update of this package:

  ```sh
  dart run tinyasr:web_threads web/
  ```

Both need a browser with WebAssembly SIMD, and a page with a content security
policy has to allow `'wasm-unsafe-eval'`.

## Tests with models

The tests of recognition itself are skipped without models:

```sh
dart tool/fetch_models.dart <folder>
TINYASR_TEST_MODELS=<folder> dart test test/library
```

## A new version of the library

The sources are in `native/third_party/tinyasr`, copied unchanged from
[a fork](https://github.com/itsezlife/tinyasr) at the commit in its `COMMIT`
file. The fork is upstream with fixes, each a commit of its own.

1. Set the commit in `native/tool/vendor.sh` and run it.
2. Push. The *tinyasr library* workflow runs the library's tests, builds every
   target and compares what each exports with the headers. When it says that
   `lib/assets/tinyasr.wasm` is another, commit its `tinyasr-wasm` artifact.
3. From a green run, publish its `tinyasr-release` artifact and write the
   manifest, where `<sha7>` is the commit the run built:

   ```sh
   gh run download <run> -n tinyasr-release -D release
   gh release create tinyasr-<sha7> --target <sha> release/*
   dart native/tool/assemble_manifest.dart release --require-all \
     --base-url https://github.com/itsezlife/mpx/releases/download/tinyasr-<sha7>/
   ```

4. Commit `native/prebuilts.json`. Until then an app without Rust has no library:
   the manifest counts only for the sources it was built from.

## Licensing

tinyasr is under the Apache License 2.0, its model files too. The licence and the
notices of what the models are made with are in this package's `LICENSE`, so
Flutter's licence page shows them.

## Docs

- [The client (ADR 0019)](../../docs/adr/0019-tinyasr-client.md)
