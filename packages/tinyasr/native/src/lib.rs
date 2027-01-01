//! tinyasr's C API (`tinyasr.h`, `tinylid.h`) as a dynamic library, and as a
//! WebAssembly module with what a page needs besides (`tinyasr_web.h`).
//!
//! The functions are upstream's own, exported from here because the crate is
//! linked in; nothing wraps them.

pub use tinyasr;

#[cfg(target_arch = "wasm32")]
mod web;
