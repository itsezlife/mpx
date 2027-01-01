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
- The manifest counts only for the sources it was built from, so after a change
  to them an app without Rust has no library until a release; CI warns.
