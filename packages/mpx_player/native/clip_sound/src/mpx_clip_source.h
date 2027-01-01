// What each system's side gives: the decoded sound as it comes, piece by piece.

#ifndef MPX_CLIP_SOURCE_H_
#define MPX_CLIP_SOURCE_H_

#include <stdint.h>

#include "mpx_clip_sound.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct mpx_clip_source mpx_clip_source;

typedef struct {
  // Interleaved; the source's own, until the next piece is asked for.
  const float* samples;
  // Of each channel.
  int64_t count;
  // When it is heard, in microseconds of the file; before 0 for what an encoder
  // put there.
  int64_t time;
  int32_t sample_rate;
  int32_t channels;
} mpx_clip_piece;

int32_t mpx_clip_source_is_available(void);

// Fills the whole of `info`, or only its error and detail, giving null.
mpx_clip_source* mpx_clip_source_open(const char* path, const char* mime_type,
                                      mpx_clip_sound_info* info);

// Gives 1 with the next piece, which has a sample at least; 0 at the end; or an
// error, whose own number goes to `detail`.
int32_t mpx_clip_source_next(mpx_clip_source* source, mpx_clip_piece* piece,
                             int32_t* detail);

// Whether the system itself leaves out what comes before the track's start.
int32_t mpx_clip_source_is_trimmed(const mpx_clip_source* source);

void mpx_clip_source_close(mpx_clip_source* source);

#ifdef __cplusplus
}
#endif

#endif  // MPX_CLIP_SOURCE_H_
