# ADR 0019: A client of tinyasr that knows nothing of mpx

**Status**: Proposed
**Date**: 2027-01-01
**Relates to**: ADR 0001 (package topology), ADR 0003 (native delivery), ADR 0020

## Context

Recognition on the device rests on a young library: a C API whose signatures broke
four times in six weeks, no releases, blocking calls, objects that are not
thread-safe. What changes with the library and what changes with our rules are
different things. The client is also useful with no chat and no mpx.

## Decided

| Concern | Decision |
|---|---|
| Package | `tinyasr`, in this repo, depending on no package of it. It may be published alone, described as unofficial. |
| Lower layer | The C API one to one, synchronous and typed, with the lifetime rules the headers leave out enforced. |
| Upper layer | A recogniser owning an isolate or a Worker, its models and runs; sealed events. |
| Rules | None. Language, threads, beam, unloading and downloads are the caller's. |
| Source | A fork we own, whose `main` mirrors upstream and whose `patched` branch is upstream plus our fixes, one commit each. Client, binary and wasm are made from one commit. |
| Delivery | Prebuilts by SHA-256 for every native target, else a build from source, else a warning and an unavailable recogniser. One-thread wasm ships in the package; the threaded one is used where the host serves it in an isolated context. |

## Consequences

- An update of the library touches one package.
- Everything above is tested over a fake client with no model.
- CI builds every target at each update; the threaded wasm needs a nightly
  toolchain, pinned to a date.
- A panic in the library ends the process. Inputs are checked before the call.

## Considered

- One package with our recognition: every library change would meet our rules.
- Patches applied at build time: no extra repo, but they break at each update.
- The lower layer only: the hardest part would be left to every user.

## Built as: the library and its delivery (2027-01-01)

- **Sources in the package.** `native/third_party/tinyasr` is `src/`, `include/`,
  the manifest and the licence of the pinned commit, unchanged (0.8 MB).
  `native/tool/vendor.sh` copies them and `--check` holds them to the commit in
  CI. A cargo git dependency was rejected: cargo clones the whole repository,
  which keeps over 1 GB of models. So a source build needs no network.
- **Wrapper crate** `tinyasr_ffi`: a `cdylib` over the C API, `lto = "fat"`,
  `panic = "abort"`. On the web it adds buffers, a clock and the workers' door
  (`include/tinyasr_web.h`).
- **Panics** end the process. Catching them would take `panic = "unwind"` and
  entry points of ours over the library's Rust API: its own `extern "C"`
  functions end the process whatever the profile says.
- **Exports** are compared with the three headers in both directions for every
  file that is built (`native/tool/check_exports.dart`).
- **Targets**: Android arm64-v8a, armeabi-v7a (with NEON, which the library's
  kernels for it are) and x86_64; iOS arm64 and both simulators; macOS, Linux
  arm64 and x86_64 (glibc 2.34); Windows x86_64 with the C runtime inside.
- **The web** carries one build of each kind, with SIMD128. The relaxed SIMD
  builds give the same results faster where a browser has it, and would double
  the files. `tinyasr.wasm` is an asset; the module with threads is a release
  file that `dart run tinyasr:web_threads` fetches by its hash.
- **No environment variable** forces a source build, only the user define: the
  hook runner hands a hook a fixed list of variables.
- **The build hook repeats `mpx_lottie`'s**: fetching by hash, compiling with Rust,
  and the warning without either. This package may depend on no other here, and a
  shared one for two hooks would be such a dependency.
- The manifest counts only for the sources it was built from, so after a change
  to them an app without Rust has no library until a release; CI warns.

## Built as: the lower layer (2027-01-01)

- **One seam** under it, `TinyasrBinding`: the functions of the two headers over
  addresses as numbers, and a few on the library's memory. Native code and a
  page differ only there, and tests put a fake in its place.
- **Lifetimes.** Models count their open runs: to close or change them under one
  is a `StateError`. An object nobody closed is freed by a finalizer, models
  after the last of their runs.
- **Checked before the call**: a beam over 64 (the library reserves room for it
  at once, or never ends), threads over 64, samples that are not finite, a text
  with a zero inside, a context score that is not positive, a sample rate out of
  1 to 768 kHz, lists of another length than the languages, an empty list of
  candidates (the library takes it for all), and any use after a close. The room
  for a log-mel picture comes from the model file, not from the header's 80
  bands. A damaged model file is not checked: a host loads files of a known hash.
- **Left out**: the two `*_set_parallel_for` on native targets. The library has
  its own threads, and a callback into Dart cannot come from a foreign one.
- **Cores** are chosen with `sched_setaffinity` of the system's C library, called
  from Dart around one synchronous call. The library's threads inherit it when
  they start. No function of ours in the crate was needed.

## Built as: the lower layer in a page (2027-01-01)

- **The same suite** runs over the module in Chrome as over the native library.
- **Threads** are workers that meet in a few shared words, not by messages: a
  step of the library lasts microseconds. The step's number and its tasks left
  are one word, so a late thread cannot take a task of the next step. They run a
  small script of their own, written by hand: a compiled Dart worker for each
  would cost its start and its memory.
- **A stale module** is known by the hash of the sources it was built from, which
  it answers (`tinyasr_web_sources`) and the package has as a constant. The
  library's own version does not change with each of its commits. The addresses
  of the package's files carry the hash too, so a browser does not keep old ones.
- **The clock** of a session is `env.now`: the module takes no function of a page.
- **A panic** is a trap. The instance is then given up.

## Built as: the recogniser (2027-01-01)

- **One engine** decides what is worked on next, the same code in an isolate and
  in a worker; a small link carries messages. The fake is that engine over a
  made-up library, so what is tested above it meets the real order of work.
- **Order**: a live run's next 320 ms, else a second of the oldest file run, and
  after each step whatever was asked meanwhile. The library lets sessions and
  files of the same models alternate, so a live run does not have to end a file.
  File runs never share the time: the second would only delay the first.
- **A cancel** completes when the run is released. Nothing is told after it.
- **Sound** of a file is a stream that is paused while two chunks wait.
- **Models as bytes** are copied once on the calling thread, straight into native
  memory the isolate then reads.
- **No hook for sound** on the isolate: a page's worker is compiled ahead and
  cannot take a function. Resampling is done before `add`.
- **The worker** is a compiled file in the package; CI compiles it again and
  compares.
