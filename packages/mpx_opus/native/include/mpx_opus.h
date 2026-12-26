/* Ogg/Opus files from samples and back.
 *
 * Samples are floats at 48 kHz; a position and a count are samples of one
 * channel. An encoder or a decoder is used by one thread at a time, any
 * thread; two of them do not know each other. A function that can fail returns
 * one of MPX_OPUS_ERR_*, all negative.
 */
#ifndef MPX_OPUS_H
#define MPX_OPUS_H

#include <stdint.h>

#ifdef _WIN32
#define MPX_OPUS_API __declspec(dllexport)
#else
#define MPX_OPUS_API __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* Changes when a function here does. */
#define MPX_OPUS_ABI_VERSION 3

enum {
  MPX_OPUS_ERR_MEMORY = -1,
  /* The bytes are not an Ogg/Opus file with sound to read. */
  MPX_OPUS_ERR_UNREADABLE = -2,
  /* The codec refused: an argument out of range, or a fault of its own. */
  MPX_OPUS_ERR_CODEC = -3,
  /* Nothing is left of the range. */
  MPX_OPUS_ERR_EMPTY = -4,
  /* The sound cannot follow the one before it in one stream. */
  MPX_OPUS_ERR_MISMATCHED = -5,
  /* No failure: bytes the call needs are not there yet. The same call is made
   * again once they are. What the bytes of a file answer then, too. */
  MPX_OPUS_WAITS = -100,
};

MPX_OPUS_API int32_t mpx_opus_abi_version(void);

/* --- Writing: one channel, 20 ms packets -------------------------------- */

typedef struct mpx_opus_encoder mpx_opus_encoder;

/* Starts a file. A page ends once it holds page_samples samples or is full.
 * serial tells the stream from others. NULL on failure, with the reason in
 * *error. */
MPX_OPUS_API mpx_opus_encoder *mpx_opus_encoder_create(int32_t bitrate,
                                                       int32_t for_voice,
                                                       int64_t page_samples,
                                                       uint32_t serial,
                                                       int32_t *error);

/* Encodes count samples. */
MPX_OPUS_API int32_t mpx_opus_encoder_add(mpx_opus_encoder *encoder,
                                          const float *samples, int64_t count);

/* Ends the page under way. */
MPX_OPUS_API int32_t mpx_opus_encoder_flush(mpx_opus_encoder *encoder);

/* Ends the file. Nothing may be added after. */
MPX_OPUS_API int32_t mpx_opus_encoder_finish(mpx_opus_encoder *encoder);

/* How many bytes of the file are waiting to be taken. */
MPX_OPUS_API int64_t mpx_opus_encoder_pending(const mpx_opus_encoder *encoder);

/* Copies the waiting bytes, all of them, to bytes, and forgets them. */
MPX_OPUS_API void mpx_opus_encoder_take(mpx_opus_encoder *encoder,
                                        uint8_t *bytes);

MPX_OPUS_API void mpx_opus_encoder_destroy(mpx_opus_encoder *encoder);

/* --- Reading ------------------------------------------------------------ */

typedef struct mpx_opus_decoder mpx_opus_decoder;

/* Opens a copy of the length bytes of a file. NULL on failure, with the reason
 * in *error. */
MPX_OPUS_API mpx_opus_decoder *mpx_opus_decoder_open(const uint8_t *bytes,
                                                     int64_t length,
                                                     int32_t *error);

/* The bytes of a file, some of which may still be on their way: mpx_core's
 * NativeSoundBytes. */
typedef struct {
  void *user;
  int64_t (*read)(void *user, int64_t offset, uint8_t *bytes, int64_t count);
  void (*close)(void *user);
  int64_t length;
} mpx_opus_bytes;

/* Opens a file over its bytes, which are the decoder's from then on. On failure
 * they stay the caller's, and so while the opening waits. A decoder over them
 * waits as well, in reading and in seeking. */
MPX_OPUS_API mpx_opus_decoder *mpx_opus_decoder_open_bytes(
    const mpx_opus_bytes *bytes, int32_t *error);

/* 1 or 2. */
MPX_OPUS_API int32_t mpx_opus_decoder_channels(const mpx_opus_decoder *decoder);

MPX_OPUS_API int64_t mpx_opus_decoder_length(const mpx_opus_decoder *decoder);

/* Reads the next count samples of each channel, interleaved, each held to
 * -1 to 1. Gives how many there were: fewer only at the end of the file and
 * where the next bytes are not there yet. */
MPX_OPUS_API int64_t mpx_opus_decoder_read(mpx_opus_decoder *decoder,
                                           float *samples, int64_t count);

/* Goes to position, 0 to the length. */
MPX_OPUS_API int32_t mpx_opus_decoder_seek(mpx_opus_decoder *decoder,
                                           int64_t position);

MPX_OPUS_API void mpx_opus_decoder_destroy(mpx_opus_decoder *decoder);

/* --- Editing: packets copied from files, never encoded again ------------- */

typedef struct mpx_opus_editor mpx_opus_editor;

/* Starts a file made of others. NULL when there is no memory. */
MPX_OPUS_API mpx_opus_editor *mpx_opus_editor_create(void);

/* Adds the whole of a file, in one stream with what was added before. A join
 * falls between packets, so up to a packet more is heard on each side of it. */
MPX_OPUS_API int32_t mpx_opus_editor_append(mpx_opus_editor *editor,
                                            const uint8_t *bytes,
                                            int64_t length);

/* Adds the samples of a file from start up to end, held to the file and exact
 * to the sample, as a stream of its own; as many as it had there. */
MPX_OPUS_API int32_t mpx_opus_editor_append_range(mpx_opus_editor *editor,
                                                  const uint8_t *bytes,
                                                  int64_t length, int64_t start,
                                                  int64_t end);

/* Writes the file. serial tells its first stream from others; the next ones
 * take the numbers after it. Nothing may be added after. */
MPX_OPUS_API int32_t mpx_opus_editor_finish(mpx_opus_editor *editor,
                                            uint32_t serial);

/* As the encoder's. */
MPX_OPUS_API int64_t mpx_opus_editor_pending(const mpx_opus_editor *editor);

MPX_OPUS_API void mpx_opus_editor_take(mpx_opus_editor *editor, uint8_t *bytes);

MPX_OPUS_API void mpx_opus_editor_destroy(mpx_opus_editor *editor);

#ifdef __cplusplus
}
#endif

#endif
