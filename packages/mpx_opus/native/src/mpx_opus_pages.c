#include "mpx_opus_pages.h"

#include <stdlib.h>
#include <string.h>

#include "mpx_opus.h"

/* The most segments a page can list; a packet takes one for each 255 bytes and
 * one more. */
#define MAX_PAGE_SEGMENTS 255

void put16(uint8_t *at, uint32_t value) {
  at[0] = (uint8_t)value;
  at[1] = (uint8_t)(value >> 8);
}

void put32(uint8_t *at, uint32_t value) {
  put16(at, value);
  put16(at + 2, value >> 16);
}

static int32_t append(pages *file, const uint8_t *bytes, size_t length) {
  if (file->capacity - file->length < length) {
    size_t capacity = file->capacity * 2 + length + 4096;
    uint8_t *grown = realloc(file->bytes, capacity);
    if (grown == NULL) return MPX_OPUS_ERR_MEMORY;
    file->bytes = grown;
    file->capacity = capacity;
  }
  memcpy(file->bytes + file->length, bytes, length);
  file->length += length;
  return 0;
}

int32_t pages_end_page(pages *file) {
  ogg_page page;
  /* A page is never cut short for its size here: what it may hold is decided
   * before a packet goes in. */
  while (ogg_stream_flush_fill(&file->ogg, &page, MAX_PAGE_SEGMENTS * 255)) {
    int32_t error = append(file, page.header, (size_t)page.header_len);
    if (error == 0) error = append(file, page.body, (size_t)page.body_len);
    if (error != 0) return error;
  }
  file->samples_in_page = 0;
  file->segments_in_page = 0;
  return ogg_stream_check(&file->ogg) ? MPX_OPUS_ERR_MEMORY : 0;
}

static int32_t put_packet(pages *file, const uint8_t *bytes, size_t length,
                          int64_t granule, int is_last) {
  ogg_packet packet;
  memset(&packet, 0, sizeof packet);
  packet.packet = (unsigned char *)bytes;
  packet.bytes = (long)length;
  packet.b_o_s = file->packets == 0;
  packet.e_o_s = is_last;
  packet.granulepos = granule;
  packet.packetno = file->packets++;
  return ogg_stream_packetin(&file->ogg, &packet) ? MPX_OPUS_ERR_MEMORY : 0;
}

int32_t pages_begin(pages *file, uint32_t serial, const uint8_t *head,
                    size_t head_length, const uint8_t *tags,
                    size_t tags_length) {
  int32_t error;
  if (file->has_stream) ogg_stream_clear(&file->ogg);
  /* The library's serial is a signed int that takes any 32 bits. */
  file->has_stream = ogg_stream_init(&file->ogg, (int)serial) == 0;
  if (!file->has_stream) return MPX_OPUS_ERR_MEMORY;
  file->packets = 0;
  /* The head has a page to itself, and so have the tags. */
  if ((error = put_packet(file, head, head_length, 0, 0)) != 0) return error;
  if ((error = pages_end_page(file)) != 0) return error;
  if ((error = put_packet(file, tags, tags_length, 0, 0)) != 0) return error;
  return pages_end_page(file);
}

int32_t pages_add(pages *file, const uint8_t *packet, size_t length,
                  int32_t samples, int64_t granule, int is_last) {
  const int32_t segments = (int32_t)(length / 255) + 1;
  int32_t error;
  if (file->segments_in_page + segments > MAX_PAGE_SEGMENTS &&
      (error = pages_end_page(file)) != 0) {
    return error;
  }
  file->segments_in_page += segments;
  file->samples_in_page += samples;
  if ((error = put_packet(file, packet, length, granule, is_last)) != 0) {
    return error;
  }
  if (is_last || file->samples_in_page >= file->page_samples) {
    return pages_end_page(file);
  }
  return 0;
}

void pages_clear(pages *file) {
  if (file->has_stream) ogg_stream_clear(&file->ogg);
  free(file->bytes);
}
