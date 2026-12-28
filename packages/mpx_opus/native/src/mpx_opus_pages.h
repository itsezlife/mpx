/* Puts Opus packets into the pages of an Ogg file. What the encoder and the
 * editor write goes through here, so their files are laid out alike. */
#ifndef MPX_OPUS_PAGES_H
#define MPX_OPUS_PAGES_H

#include <stddef.h>
#include <stdint.h>

#include <ogg/ogg.h>

#define SAMPLE_RATE 48000

typedef struct pages {
  ogg_stream_state ogg;
  int has_stream;

  /* A page ends once it holds this many samples, or is full. */
  int64_t page_samples;
  int64_t samples_in_page;
  int32_t segments_in_page;

  int64_t packets;

  /* Bytes of the file not taken yet. */
  uint8_t *bytes;
  size_t length;
  size_t capacity;
} pages;

/* Each gives 0 or one of MPX_OPUS_ERR_*. */

/* Starts a stream, after the end of the one before if there was one: a page for
 * the head and pages for the tags. */
int32_t pages_begin(pages *file, uint32_t serial, const uint8_t *head,
                    size_t head_length, const uint8_t *tags,
                    size_t tags_length);

/* Adds a packet of samples samples. granule is where it ends, the samples a
 * player skips counted; the last one of a stream may end inside its packet. */
int32_t pages_add(pages *file, const uint8_t *packet, size_t length,
                  int32_t samples, int64_t granule, int is_last);

/* Ends the page under way; nothing when it is empty. */
int32_t pages_end_page(pages *file);

void pages_clear(pages *file);

void put16(uint8_t *at, uint32_t value);
void put32(uint8_t *at, uint32_t value);

#endif
