/* What the WebAssembly builds of this package export besides tinyasr.h and
 * tinylid.h. Imports: `env.now() -> f64`, monotonic seconds; the build with
 * threads also `env.memory` (shared) and
 * `env.parallel_for(n, task, ctx)`, which calls tinyasr_web_task(task, ctx, i)
 * for every i in [0, n) on its workers and the calling thread and returns when
 * all have run. */
#ifndef TINYASR_WEB_H
#define TINYASR_WEB_H

#include "tinyasr.h"

#ifdef __wasm__

/* A buffer of n bytes in the module's memory, 16-byte aligned, and its
 * release with the same n. NULL when there is no memory. */
uint8_t *tinyasr_alloc(size_t n);
void tinyasr_dealloc(uint8_t *p, size_t n);

/* The clock to pass to tinyasr_session_new: env.now. Without it a session in
 * the browser cannot tell that it falls behind. */
double (*tinyasr_clock(void))(void);

/* The hash of the sources the module was built from, or "" when its builder
 * did not say. A module that a host serves from elsewhere may be older than
 * the code that loads it; the version of the library does not tell. */
const char *tinyasr_web_sources(void);

#ifdef __wasm_atomics__

/* The parallel_for to pass to tinyasr_set_parallel_for and
 * tinylid_set_parallel_for: env.parallel_for. */
tinyasr_parallel_for tinyasr_web_parallel_for(void);

/* One task of a step that env.parallel_for was given. Only while that call
 * has not returned. */
void tinyasr_web_task(tinyasr_task task, void *ctx, size_t i);

#endif
#endif
#endif
