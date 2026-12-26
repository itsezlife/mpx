#include <stdlib.h>
#include <string.h>

#include <ogg/ogg.h>
#include <opus.h>

#include "mpx_opus.h"

#define SAMPLE_RATE 48000
#define PACKET_SAMPLES 960
/* The most one packet of 20 ms can take. */
#define MAX_PACKET_BYTES 1275
/* The most segments a page can list; a packet takes one for each 255 bytes and
 * one more. */
#define MAX_PAGE_SEGMENTS 255

struct mpx_opus_encoder {
  OpusEncoder *opus;
  ogg_stream_state ogg;

  /* Samples the encoder answers late by; a player skips them. */
  int32_t pre_skip;
  int64_t page_samples;

  /* Samples added, and packets made of them. */
  int64_t samples;
  int64_t packets;

  /* Samples waiting for a whole packet. */
  float waiting[PACKET_SAMPLES];
  int32_t waiting_count;

  int64_t page_packets;
  int32_t page_segments;

  /* Bytes of the file not taken yet. */
  uint8_t *bytes;
  size_t length;
  size_t capacity;
};

static void put16(uint8_t *at, uint32_t value) {
  at[0] = (uint8_t)value;
  at[1] = (uint8_t)(value >> 8);
}

static void put32(uint8_t *at, uint32_t value) {
  put16(at, value);
  put16(at + 2, value >> 16);
}

static int32_t append(mpx_opus_encoder *encoder, const uint8_t *bytes,
                      size_t length) {
  if (encoder->capacity - encoder->length < length) {
    size_t capacity = encoder->capacity * 2 + length + 4096;
    uint8_t *grown = realloc(encoder->bytes, capacity);
    if (grown == NULL) return MPX_OPUS_ERR_MEMORY;
    encoder->bytes = grown;
    encoder->capacity = capacity;
  }
  memcpy(encoder->bytes + encoder->length, bytes, length);
  encoder->length += length;
  return 0;
}

/* Ends the page under way; nothing when it is empty. */
static int32_t end_page(mpx_opus_encoder *encoder) {
  ogg_page page;
  /* A page is never cut short for its size here: what it may hold is decided
   * before a packet goes in. */
  while (ogg_stream_flush_fill(&encoder->ogg, &page,
                               MAX_PAGE_SEGMENTS * 255)) {
    int32_t error = append(encoder, page.header, (size_t)page.header_len);
    if (error == 0) error = append(encoder, page.body, (size_t)page.body_len);
    if (error != 0) return error;
  }
  encoder->page_packets = 0;
  encoder->page_segments = 0;
  return ogg_stream_check(&encoder->ogg) ? MPX_OPUS_ERR_MEMORY : 0;
}

static int32_t write_heads(mpx_opus_encoder *encoder) {
  const char *vendor = opus_get_version_string();
  const size_t vendor_length = strlen(vendor);
  uint8_t head[19] = "OpusHead";
  uint8_t tags[256] = "OpusTags";
  ogg_packet packet;
  int32_t error;

  head[8] = 1; /* version */
  head[9] = 1; /* channels */
  put16(head + 10, (uint32_t)encoder->pre_skip);
  put32(head + 12, SAMPLE_RATE);
  /* No gain, and the mapping of one or two channels: zeros. */

  memset(&packet, 0, sizeof packet);
  packet.packet = head;
  packet.bytes = sizeof head;
  packet.b_o_s = 1;
  if (ogg_stream_packetin(&encoder->ogg, &packet)) return MPX_OPUS_ERR_MEMORY;
  /* The head has a page to itself, and so have the tags. */
  if ((error = end_page(encoder)) != 0) return error;

  if (vendor_length > sizeof tags - 16) return MPX_OPUS_ERR_CODEC;
  put32(tags + 8, (uint32_t)vendor_length);
  memcpy(tags + 12, vendor, vendor_length);
  /* No comments: a count of zero. */

  memset(&packet, 0, sizeof packet);
  packet.packet = tags;
  packet.bytes = (long)(16 + vendor_length);
  packet.packetno = 1;
  if (ogg_stream_packetin(&encoder->ogg, &packet)) return MPX_OPUS_ERR_MEMORY;
  return end_page(encoder);
}

mpx_opus_encoder *mpx_opus_encoder_create(int32_t bitrate, int32_t for_voice,
                                          int64_t page_samples, uint32_t serial,
                                          int32_t *error) {
  int status = OPUS_OK;
  mpx_opus_encoder *encoder = calloc(1, sizeof *encoder);
  *error = MPX_OPUS_ERR_MEMORY;
  if (encoder == NULL) return NULL;
  /* The library's serial is a signed int that takes any 32 bits. */
  if (ogg_stream_init(&encoder->ogg, (int)serial)) {
    free(encoder);
    return NULL;
  }
  encoder->page_samples = page_samples;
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
  *error = status == OPUS_OK            ? write_heads(encoder)
           : status == OPUS_ALLOC_FAIL ? MPX_OPUS_ERR_MEMORY
                                       : MPX_OPUS_ERR_CODEC;
  if (*error == 0) return encoder;
  mpx_opus_encoder_destroy(encoder);
  return NULL;
}

/* Encodes the waiting samples, a whole packet of them. */
static int32_t encode_packet(mpx_opus_encoder *encoder, int is_last) {
  uint8_t bytes[MAX_PACKET_BYTES];
  ogg_packet packet;
  const int32_t length = opus_encode_float(
      encoder->opus, encoder->waiting, PACKET_SAMPLES, bytes, sizeof bytes);
  const int32_t segments = length / 255 + 1;
  int32_t error;
  if (length < 0) return MPX_OPUS_ERR_CODEC;
  if (encoder->page_segments + segments > MAX_PAGE_SEGMENTS &&
      (error = end_page(encoder)) != 0) {
    return error;
  }
  encoder->waiting_count = 0;
  encoder->packets++;
  encoder->page_packets++;
  encoder->page_segments += segments;

  memset(&packet, 0, sizeof packet);
  packet.packet = bytes;
  packet.bytes = length;
  packet.e_o_s = is_last;
  packet.packetno = encoder->packets + 1;
  /* Where the packet ends, the skipped samples counted. The last one says where
   * the sound ends, inside it, so the silence that fills it is not played. */
  packet.granulepos = is_last ? encoder->samples + encoder->pre_skip
                              : encoder->packets * PACKET_SAMPLES;
  if (ogg_stream_packetin(&encoder->ogg, &packet)) return MPX_OPUS_ERR_MEMORY;
  if (is_last ||
      encoder->page_packets * PACKET_SAMPLES >= encoder->page_samples) {
    return end_page(encoder);
  }
  return 0;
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
  return end_page(encoder);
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
  return (int64_t)encoder->length;
}

void mpx_opus_encoder_take(mpx_opus_encoder *encoder, uint8_t *bytes) {
  if (encoder->length > 0) memcpy(bytes, encoder->bytes, encoder->length);
  encoder->length = 0;
}

void mpx_opus_encoder_destroy(mpx_opus_encoder *encoder) {
  if (encoder == NULL) return;
  ogg_stream_clear(&encoder->ogg);
  opus_encoder_destroy(encoder->opus);
  free(encoder->bytes);
  free(encoder);
}

int32_t mpx_opus_abi_version(void) { return MPX_OPUS_ABI_VERSION; }
