#include <stdlib.h>
#include <string.h>

#include <opusfile.h>

#include "mpx_opus.h"

/* Samples of each channel in one call to the library. */
#define MAX_READ (1 << 16)

struct mpx_opus_decoder {
  OggOpusFile *file;
  uint8_t *bytes;
  int32_t channels;
  int64_t length;
  /* The next sample to give. The file's own place is ahead of it after a
   * stretch that is missing. */
  int64_t position;
};

mpx_opus_decoder *mpx_opus_decoder_open(const uint8_t *bytes, int64_t length,
                                        int32_t *error) {
  mpx_opus_decoder *decoder;
  int status = 0;
  int link;
  *error = MPX_OPUS_ERR_UNREADABLE;
  if (length <= 0) return NULL;
  *error = MPX_OPUS_ERR_MEMORY;
  decoder = calloc(1, sizeof *decoder);
  if (decoder == NULL) return NULL;
  decoder->bytes = malloc((size_t)length);
  if (decoder->bytes == NULL) {
    free(decoder);
    return NULL;
  }
  memcpy(decoder->bytes, bytes, (size_t)length);
  decoder->file = op_open_memory(decoder->bytes, (size_t)length, &status);
  if (decoder->file == NULL) {
    if (status != OP_EFAULT) *error = MPX_OPUS_ERR_UNREADABLE;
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
  if (count > decoder->length - decoder->position) {
    count = decoder->length - decoder->position;
  }
  while (done < count) {
    const int64_t read =
        read_some(decoder, samples + done * decoder->channels, count - done);
    if (read < 0) return read;
    done += read;
    decoder->position += read;
  }
  return count;
}

int32_t mpx_opus_decoder_seek(mpx_opus_decoder *decoder, int64_t position) {
  /* The library cannot stand at the end; nothing is read there anyway. */
  const int status = position == decoder->length
                         ? 0
                         : op_pcm_seek(decoder->file, position);
  if (status == 0) {
    decoder->position = position;
    return 0;
  }
  return status == OP_EFAULT ? MPX_OPUS_ERR_MEMORY : MPX_OPUS_ERR_CODEC;
}

void mpx_opus_decoder_destroy(mpx_opus_decoder *decoder) {
  if (decoder == NULL) return;
  op_free(decoder->file);
  free(decoder->bytes);
  free(decoder);
}
