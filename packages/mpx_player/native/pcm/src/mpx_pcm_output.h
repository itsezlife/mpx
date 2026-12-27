// The output of one player: the system's, or one that is heard by nobody.
//
// A call waits for the system as long as it takes, so all of them are made on
// one queue that nothing else waits for.

#ifndef MPX_PCM_OUTPUT_H_
#define MPX_PCM_OUTPUT_H_

#include <stdint.h>

typedef struct mpx_pcm_output mpx_pcm_output;

typedef struct {
  void* user;
  // Fills `out` with the next `frames` stereo frames, the first of which
  // leaves the device at `leaves`, by mpx_pcm_now. On the device's thread.
  void (*take)(void* user, float* out, int32_t frames, int64_t leaves);
  // The device of the output `id` is gone, and the output with it. On any
  // thread, which must not come back to the output from here.
  void (*lost)(void* user, int64_t id);
} mpx_pcm_taker;

// Opens the device `id`, a Mac's own name for it, or the one the system uses
// for null; on iOS always that one. Null when it is not there.
// `latency` is that of a silent one, in nanoseconds.
mpx_pcm_output* mpx_pcm_output_open(int32_t kind, const char* id,
                                    int64_t latency,
                                    const mpx_pcm_taker* taker);

// What `lost` names it by: no other output ever has the same.
int64_t mpx_pcm_output_id(const mpx_pcm_output* output);

// Starts it, if it does not run. 0 when it cannot.
int32_t mpx_pcm_output_start(mpx_pcm_output* output);

// By its own word: the system may have stopped it.
int32_t mpx_pcm_output_is_running(mpx_pcm_output* output);

// Returns once `take` runs no more.
void mpx_pcm_output_stop(mpx_pcm_output* output);

// Leaves it as the system leaves one whose sound service was lost: it takes
// nothing, does not start again and says nothing. For tests, the silent one
// alone.
void mpx_pcm_output_break(mpx_pcm_output* output);

// Stops it and frees it. Neither function of the taker runs or is called once
// this returned.
void mpx_pcm_output_close(mpx_pcm_output* output);

#endif  // MPX_PCM_OUTPUT_H_
