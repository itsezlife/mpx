// The sound of a media file as samples, through the system's own decoder.
//
// A sound is read by one thread at a time, which may be another for each call.
// Every call but `mpx_clip_sound_is_available` may take its time: none is for
// the main thread.

#ifndef MPX_CLIP_SOUND_H_
#define MPX_CLIP_SOUND_H_

#include <stdint.h>

#if defined(_WIN32)
#define MPX_CLIP_SOUND_EXPORT __declspec(dllexport)
#else
#define MPX_CLIP_SOUND_EXPORT __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef struct mpx_clip_sound mpx_clip_sound;

// Why a sound cannot be read.
enum {
  // The system has no decoder for it.
  MPX_CLIP_SOUND_UNSUPPORTED = -1,
  MPX_CLIP_SOUND_NO_SOUND = -2,
  MPX_CLIP_SOUND_UNREADABLE = -3,
};

typedef struct {
  // Microseconds; -1 where the file does not say.
  int64_t duration;
  int32_t sample_rate;
  int32_t channels;
  // One of the numbers above, or 0.
  int32_t error;
  // The system's own number of the error, for a log.
  int32_t detail;
} mpx_clip_sound_info;

// Whether this system has the decoders at all: a Windows without its media
// features has none.
MPX_CLIP_SOUND_EXPORT int32_t mpx_clip_sound_is_available(void);

// Opens the first sound track of the file at `path`. What `mime_type` says it
// is counts more than the file's name. Null, with `info->error`, when it cannot
// be read. Texts are UTF-8. `start` is when the track
// begins and `before` how much of its samples comes before that, in
// microseconds, as the file says: each is heeded where the system does not.
MPX_CLIP_SOUND_EXPORT mpx_clip_sound* mpx_clip_sound_open(
    const char* path, const char* mime_type, int64_t start, int64_t before,
    mpx_clip_sound_info* info);

// Writes the next `count` samples of each channel, interleaved and within -1
// and 1, and gives how many there were: fewer at the end, 0 after it, and a
// number above when it cannot go on. What came before an error is given first.
//
// The first sample is the file's zero: a sound that begins later has silence
// before it, and what an encoder put before zero is left out.
MPX_CLIP_SOUND_EXPORT int64_t mpx_clip_sound_read(mpx_clip_sound* sound,
                                                  float* samples,
                                                  int64_t count);

// The system's own number of the last error, for a log.
MPX_CLIP_SOUND_EXPORT int32_t
mpx_clip_sound_detail(const mpx_clip_sound* sound);

// Frees it and its decoder.
MPX_CLIP_SOUND_EXPORT void mpx_clip_sound_close(void* sound);

#ifdef __cplusplus
}
#endif

#endif  // MPX_CLIP_SOUND_H_
