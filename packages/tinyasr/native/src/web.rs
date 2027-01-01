//! What a page needs besides the C API (`include/tinyasr_web.h`): buffers it
//! can fill, its clock, and in the build with atomics its workers.
//!
//! Adapted from the module upstream builds for its demo page.

use core::alloc::Layout;
use core::ffi::c_char;
use core::ptr;
use std::ffi::CString;
use std::sync::OnceLock;

#[link(wasm_import_module = "env")]
unsafe extern "C" {
    safe fn now() -> f64;
}

fn layout(n: usize) -> Option<Layout> {
    // 16 bytes: enough for samples and for a model file.
    Layout::from_size_align(n.max(1), 16).ok()
}

/// See `tinyasr_web.h`.
#[unsafe(no_mangle)]
pub extern "C" fn tinyasr_alloc(n: usize) -> *mut u8 {
    match layout(n) {
        // SAFETY: the size is not zero.
        Some(layout) => unsafe { std::alloc::alloc(layout) },
        None => ptr::null_mut(),
    }
}

/// See `tinyasr_web.h`.
///
/// # Safety
/// `p` is null or came from `tinyasr_alloc(n)` and was not released yet.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tinyasr_dealloc(p: *mut u8, n: usize) {
    if p.is_null() {
        return;
    }
    if let Some(layout) = layout(n) {
        // SAFETY: the caller's promise; the layout is the one of the same n.
        unsafe { std::alloc::dealloc(p, layout) }
    }
}

/// See `tinyasr_web.h`.
#[unsafe(no_mangle)]
pub extern "C" fn tinyasr_web_sources() -> *const c_char {
    static SOURCES: OnceLock<CString> = OnceLock::new();
    // Set by native/tool/build_web.sh.
    SOURCES
        .get_or_init(|| {
            CString::new(option_env!("TINYASR_SOURCE_HASH").unwrap_or("")).unwrap_or_default()
        })
        .as_ptr()
}

extern "C" fn clock() -> f64 {
    now()
}

/// See `tinyasr_web.h`.
#[unsafe(no_mangle)]
pub extern "C" fn tinyasr_clock() -> extern "C" fn() -> f64 {
    clock
}

#[cfg(target_feature = "atomics")]
mod threads {
    use core::ffi::c_void;

    type Task = unsafe extern "C" fn(ctx: *mut c_void, i: usize);
    type ParallelFor = unsafe extern "C" fn(*mut c_void, usize, Task, *mut c_void);

    #[link(wasm_import_module = "env")]
    unsafe extern "C" {
        fn parallel_for(n: usize, task: Task, ctx: *mut c_void);
    }

    unsafe extern "C" fn host(_user: *mut c_void, n: usize, task: Task, ctx: *mut c_void) {
        // SAFETY: the page runs every task before it returns, so ctx is alive.
        unsafe { parallel_for(n, task, ctx) }
    }

    /// See `tinyasr_web.h`.
    #[unsafe(no_mangle)]
    pub extern "C" fn tinyasr_web_parallel_for() -> ParallelFor {
        host
    }

    /// See `tinyasr_web.h`.
    ///
    /// # Safety
    /// `task` and `ctx` came from an `env.parallel_for` that has not returned.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn tinyasr_web_task(task: Task, ctx: *mut c_void, i: usize) {
        // SAFETY: the caller's promise.
        unsafe { task(ctx, i) }
    }
}
