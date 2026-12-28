#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <opusfile.h>

#include "mpx_opus.h"

/* Samples of each channel in one call to the library. */
#define MAX_READ (1 << 16)

struct mpx_opus_decoder {
  OggOpusFile *file;
  /* The whole file, or where it is read from and the next byte there. */
  uint8_t *held;
  mpx_opus_bytes bytes;
  int64_t offset;
  /* Whether the call under way came to a byte that is not there yet: the
   * library tells every failed reading alike, or as another failure. */
  int waits;
  int32_t channels;
  int64_t length;
  /* The next sample to give. The file's own place is ahead of it after a
   * stretch that is missing. */
  int64_t position;
};

static int on_read(void *stream, unsigned char *at, int count) {
  mpx_opus_decoder *decoder = stream;
  const int64_t read = decoder->bytes.read(decoder->bytes.user, decoder->offset,
                                           at, count);
  if (read == MPX_OPUS_WAITS) decoder->waits = 1;
  if (read < 0) return -1;
  decoder->offset += read;
  return (int)read;
}

static int on_seek(void *stream, opus_int64 offset, int whence) {
  mpx_opus_decoder *decoder = stream;
  if (whence == SEEK_CUR) offset += decoder->offset;
  if (whence == SEEK_END) offset += decoder->bytes.length;
  if (offset < 0) return -1;
  decoder->offset = offset;
  return 0;
}

static opus_int64 on_tell(void *stream) {
  return ((mpx_opus_decoder *)stream)->offset;
}

/* Takes the opened file, or frees the decoder where there is none. */
static mpx_opus_decoder *opened(mpx_opus_decoder *decoder, int status,
                                int32_t *error) {
  int link;
  if (decoder->file == NULL) {
    *error = decoder->waits         ? MPX_OPUS_WAITS
             : status == OP_EFAULT ? MPX_OPUS_ERR_MEMORY
                                   : MPX_OPUS_ERR_UNREADABLE;
    mpx_opus_decoder_destroy(decoder);
    return NULL;
  }
  decoder->length = op_pcm_total(decoder->file, -1);
  if (decoder->length < 0) decoder->length = 0;
  /* A file may be several streams end to end: it is mono when all are. */
  decoder->channels = 1;
  for (link = 0; link < op_link_count(decoder->file); link++) {
    if (op_channel_count(decoder->file, link) != 1) decoder->channels = 2;
  }
  *error = 0;
  return decoder;
}

mpx_opus_decoder *mpx_opus_decoder_open(const uint8_t *bytes, int64_t length,
                                        int32_t *error) {
  mpx_opus_decoder *decoder;
  int status = 0;
  *error = MPX_OPUS_ERR_UNREADABLE;
  if (length <= 0) return NULL;
  *error = MPX_OPUS_ERR_MEMORY;
  decoder = calloc(1, sizeof *decoder);
  if (decoder == NULL) return NULL;
  decoder->held = malloc((size_t)length);
  if (decoder->held == NULL) {
    free(decoder);
    return NULL;
  }
  memcpy(decoder->held, bytes, (size_t)length);
  decoder->file = op_open_memory(decoder->held, (size_t)length, &status);
  return opened(decoder, status, error);
}

mpx_opus_decoder *mpx_opus_decoder_open_bytes(const mpx_opus_bytes *bytes,
                                              int32_t *error) {
  const OpusFileCallbacks callbacks = {on_read, on_seek, on_tell, NULL};
  mpx_opus_decoder *decoder;
  int status = 0;
  *error = MPX_OPUS_ERR_MEMORY;
  decoder = calloc(1, sizeof *decoder);
  if (decoder == NULL) return NULL;
  decoder->bytes = *bytes;
  /* The caller's until the file is open. */
  decoder->bytes.close = NULL;
  decoder->file = op_open_callbacks(decoder, &callbacks, NULL, 0, &status);
  decoder = opened(decoder, status, error);
  if (decoder != NULL) decoder->bytes.close = bytes->close;
  return decoder;
}

int32_t mpx_opus_decoder_channels(const mpx_opus_decoder *decoder) {
  return decoder->channels;
}

int64_t mpx_opus_decoder_length(const mpx_opus_decoder *decoder) {
  return decoder->length;
}

/* Reads up to room samples of each channel to at, silence where the file has a
 * hole or ends before the length it states: sound after a hole stays in its
 * place, and the file is as long as it said. */
static int64_t read_some(mpx_opus_decoder *decoder, float *at, int64_t room) {
  const int32_t channels = decoder->channels;
  const int64_t gap = op_pcm_tell(decoder->file) - decoder->position;
  int64_t read = 0;
  int i;
  if (room > MAX_READ) room = MAX_READ;
  if (gap <= 0) {
    const int size = (int)room * channels;
    do {
      read = channels == 1
                 ? op_read_float(decoder->file, at, size, NULL)
                 : op_read_float_stereo(decoder->file, at, size);
      if (read == OP_HOLE) return 0;
    } while (read == OP_EBADPACKET);
    if (read == OP_EFAULT) return MPX_OPUS_ERR_MEMORY;
    if (read < 0) return MPX_OPUS_ERR_CODEC;
    for (i = 0; i < read * channels; i++) {
      /* A loud sound can come back a little louder than it went in. */
      if (at[i] > 1.f) at[i] = 1.f;
      if (at[i] < -1.f) at[i] = -1.f;
    }
  }
  if (read == 0) {
    read = gap > 0 && gap < room ? gap : room;
    memset(at, 0, (size_t)(read * channels) * sizeof *at);
  }
  return read;
}

int64_t mpx_opus_decoder_read(mpx_opus_decoder *decoder, float *samples,
                              int64_t count) {
  int64_t done = 0;
  decoder->waits = 0;
  if (count > decoder->length - decoder->position) {
    count = decoder->length - decoder->position;
  }
  while (done < count) {
    const int64_t read =
        read_some(decoder, samples + done * decoder->channels, count - done);
    /* The library stands where it was, so the next call goes on from here. */
    if (read < 0 && decoder->waits) return done > 0 ? done : MPX_OPUS_WAITS;
    if (read < 0) return read;
    done += read;
    decoder->position += read;
  }
  return done;
}

int32_t mpx_opus_decoder_seek(mpx_opus_decoder *decoder, int64_t position) {
  int status;
  decoder->waits = 0;
  /* The library cannot stand at the end; nothing is read there anyway. */
  status = position == decoder->length ? 0
                                       : op_pcm_seek(decoder->file, position);
  if (status == 0) {
    decoder->position = position;
    return 0;
  }
  if (decoder->waits) return MPX_OPUS_WAITS;
  return status == OP_EFAULT ? MPX_OPUS_ERR_MEMORY : MPX_OPUS_ERR_CODEC;
}

void mpx_opus_decoder_destroy(mpx_opus_decoder *decoder) {
  if (decoder == NULL) return;
  op_free(decoder->file);
  if (decoder->bytes.close != NULL) decoder->bytes.close(decoder->bytes.user);
  free(decoder->held);
  free(decoder);
}
