/* mpx_animation: flat C ABI over libvpx's VP9 encoder, for short animations
 * with transparency. Hand-written; the only API of this library, which is
 * apart from mpx_video so that an app carries it only when it asks for it.
 *
 * VP9 has no alpha. An animation is two streams of the same length: the
 * colour, and the alpha as the luma of a second one. The container that ties
 * them together is the caller's to write.
 *
 * It is encoded in passes over all its frames, in the same order each time: one
 * that only looks (MPX_ANIMATION_LOOK), then as many as the caller likes, each at a
 * quality of its own. A pass is begin, add for each frame, end; beginning
 * another one drops what an unfinished one made.
 *
 * Threading: a handle is used by one thread at a time. A call runs on that
 * thread and up to `threads` more for each stream, all ended or idle when it
 * returns.
 */
#ifndef MPX_ANIMATION_H
#define MPX_ANIMATION_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* The library is built with hidden visibility; only this ABI is exported. */
#define MPX_ANIMATION_API __attribute__((visibility("default")))

/* Status codes: 0 is success, every failure is negative. */
enum {
  MPX_ANIMATION_OK = 0,
  MPX_ANIMATION_INVALID_ARGUMENT = -1, /* a null pointer, or a number out of its range */
  MPX_ANIMATION_OUT_OF_ORDER = -2,     /* a pass before the one that looks, a frame outside a pass, more or fewer frames than were promised */
  MPX_ANIMATION_INTERNAL = -3          /* allocation or encoder failure */
};

enum {
  MPX_ANIMATION_MAX_EDGE = 2048,
  MPX_ANIMATION_MAX_FRAMES = 1000,
  MPX_ANIMATION_MAX_FRAME_RATE = 240
};

/* The quality of the first pass, which makes no packets. */
enum { MPX_ANIMATION_LOOK = -1 };

/* The qualities, the best being the smallest. Those below it are left out: near 0
 * the encoder goes over to a lossless mode, in which it was seen to make fewer
 * packets than frames. */
enum { MPX_ANIMATION_BEST_QUALITY = 4, MPX_ANIMATION_WORST_QUALITY = 63 };

enum { MPX_ANIMATION_ABI_VERSION = 1 };

typedef struct MpxAnimation MpxAnimation; /* opaque */

/* The load probe: returns MPX_ANIMATION_ABI_VERSION. */
MPX_ANIMATION_API uint32_t mpx_animation_abi_version(void);

/* Begins an animation of frame_count frames of width x height. On failure
 * returns a negative status and sets *out_handle to NULL. */
MPX_ANIMATION_API int32_t mpx_animation_open(uint32_t width, uint32_t height,
                        uint32_t frame_rate, uint32_t frame_count, uint32_t threads,
                        MpxAnimation **out_handle);

/* Begins a pass: MPX_ANIMATION_LOOK, or a quality from
 * MPX_ANIMATION_BEST_QUALITY to MPX_ANIMATION_WORST_QUALITY. */
MPX_ANIMATION_API int32_t mpx_animation_begin(MpxAnimation *handle, int32_t quality);

/* Gives the pass its next frame: premultiplied RGBA (byte order R, G, B, A),
 * rows without padding. It is read before the call returns. */
MPX_ANIMATION_API int32_t mpx_animation_add(MpxAnimation *handle, const uint8_t *rgba);

/* The bytes of all packets of the pass so far. */
MPX_ANIMATION_API size_t mpx_animation_bytes(const MpxAnimation *handle);

/* How many frames those packets are of. It runs behind the frames given, as the
 * encoder looks ahead. */
MPX_ANIMATION_API uint32_t mpx_animation_ready(const MpxAnimation *handle);

/* Ends the pass after its last frame. */
MPX_ANIMATION_API int32_t mpx_animation_end(MpxAnimation *handle);

/* The packet of one frame of the ended pass: the colour's, or the alpha's.
 * *out_data is good until the next begin or free. */
MPX_ANIMATION_API int32_t mpx_animation_packet(const MpxAnimation *handle, uint32_t frame,
                        uint32_t alpha, const uint8_t **out_data, size_t *out_size,
                        uint32_t *out_is_key);

/* Releases a handle. NULL is accepted. */
MPX_ANIMATION_API void mpx_animation_free(MpxAnimation *handle);

#ifdef __cplusplus
}
#endif

#endif
