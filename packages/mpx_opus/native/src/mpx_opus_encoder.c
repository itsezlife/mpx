#include <stdlib.h>
#include <string.h>

#include <opus.h>

#include "mpx_opus.h"
#include "mpx_opus_pages.h"

#define PACKET_SAMPLES 960
/* The most one packet of 20 ms can take. */
#define MAX_PACKET_BYTES 1275

struct mpx_opus_encoder {
  OpusEncoder *opus;
  pages file;

  /* Samples the encoder answers late by; a player skips them. */
  int32_t pre_skip;

  /* Samples added, and packets made of them. */
  int64_t samples;
  int64_t packets;

  /* Samples waiting for a whole packet. */
  float waiting[PACKET_SAMPLES];
  int32_t waiting_count;
};

static int32_t write_heads(mpx_opus_encoder *encoder, uint32_t serial) {
  const char *vendor = opus_get_version_string();
  const size_t vendor_length = strlen(vendor);
  uint8_t head[19] = "OpusHead";
  uint8_t tags[256] = "OpusTags";

  head[8] = 1; /* version */
  head[9] = 1; /* channels */
  put16(head + 10, (uint32_t)encoder->pre_skip);
  put32(head + 12, SAMPLE_RATE);
  /* No gain, and the mapping of one or two channels: zeros. */

  if (vendor_length > sizeof tags - 16) return MPX_OPUS_ERR_CODEC;
  put32(tags + 8, (uint32_t)vendor_length);
  memcpy(tags + 12, vendor, vendor_length);
  /* No comments: a count of zero. */

  return pages_begin(&encoder->file, serial, head, sizeof head, tags,
                     16 + vendor_length);
}

mpx_opus_encoder *mpx_opus_encoder_create(int32_t bitrate, int32_t for_voice,
                                          int64_t page_samples, uint32_t serial,
                                          int32_t *error) {
  int status = OPUS_OK;
  mpx_opus_encoder *encoder = calloc(1, sizeof *encoder);
  *error = MPX_OPUS_ERR_MEMORY;
  if (encoder == NULL) return NULL;
  encoder->file.page_samples = page_samples;
  encoder->opus = opus_encoder_create(
      SAMPLE_RATE, 1,
      for_voice ? OPUS_APPLICATION_VOIP : OPUS_APPLICATION_AUDIO, &status);
  if (status == OPUS_OK) {
    status = opus_encoder_ctl(encoder->opus, OPUS_SET_BITRATE(bitrate));
  }
  if (status == OPUS_OK) {
    status =
        opus_encoder_ctl(encoder->opus, OPUS_GET_LOOKAHEAD(&encoder->pre_skip));
  }
  *error = status == OPUS_OK            ? write_heads(encoder, serial)
           : status == OPUS_ALLOC_FAIL ? MPX_OPUS_ERR_MEMORY
                                       : MPX_OPUS_ERR_CODEC;
  if (*error == 0) return encoder;
  mpx_opus_encoder_destroy(encoder);
  return NULL;
}

/* Encodes the waiting samples, a whole packet of them. */
static int32_t encode_packet(mpx_opus_encoder *encoder, int is_last) {
  uint8_t bytes[MAX_PACKET_BYTES];
  const int32_t length = opus_encode_float(
      encoder->opus, encoder->waiting, PACKET_SAMPLES, bytes, sizeof bytes);
  if (length < 0) return MPX_OPUS_ERR_CODEC;
  encoder->waiting_count = 0;
  encoder->packets++;
  /* Where the packet ends, the skipped samples counted. The last one says where
   * the sound ends, inside it, so the silence that fills it is not played. */
  return pages_add(&encoder->file, bytes, (size_t)length, PACKET_SAMPLES,
                   is_last ? encoder->samples + encoder->pre_skip
                           : encoder->packets * PACKET_SAMPLES,
                   is_last);
}

int32_t mpx_opus_encoder_add(mpx_opus_encoder *encoder, const float *samples,
                             int64_t count) {
  while (count > 0) {
    int64_t part = PACKET_SAMPLES - encoder->waiting_count;
    if (part > count) part = count;
    memcpy(encoder->waiting + encoder->waiting_count, samples,
           (size_t)part * sizeof *samples);
    encoder->waiting_count += (int32_t)part;
    encoder->samples += part;
    samples += part;
    count -= part;
    if (encoder->waiting_count == PACKET_SAMPLES) {
      const int32_t error = encode_packet(encoder, 0);
      if (error != 0) return error;
    }
  }
  return 0;
}

int32_t mpx_opus_encoder_flush(mpx_opus_encoder *encoder) {
  return pages_end_page(&encoder->file);
}

int32_t mpx_opus_encoder_finish(mpx_opus_encoder *encoder) {
  /* The encoder holds the last pre_skip samples back: silence pushes them out.
   * There is always one packet to come, so there is one to call the last. */
  const int64_t end = encoder->samples + encoder->pre_skip;
  int32_t error = 0;
  while (error == 0 && encoder->packets * PACKET_SAMPLES < end) {
    memset(encoder->waiting + encoder->waiting_count, 0,
           (size_t)(PACKET_SAMPLES - encoder->waiting_count) *
               sizeof *encoder->waiting);
    error =
        encode_packet(encoder, (encoder->packets + 1) * PACKET_SAMPLES >= end);
  }
  return error;
}

int64_t mpx_opus_encoder_pending(const mpx_opus_encoder *encoder) {
  return (int64_t)encoder->file.length;
}

void mpx_opus_encoder_take(mpx_opus_encoder *encoder, uint8_t *bytes) {
  if (encoder->file.length > 0) {
    memcpy(bytes, encoder->file.bytes, encoder->file.length);
  }
  encoder->file.length = 0;
}

void mpx_opus_encoder_destroy(mpx_opus_encoder *encoder) {
  if (encoder == NULL) return;
  pages_clear(&encoder->file);
  opus_encoder_destroy(encoder->opus);
  free(encoder);
}

int32_t mpx_opus_abi_version(void) { return MPX_OPUS_ABI_VERSION; }
