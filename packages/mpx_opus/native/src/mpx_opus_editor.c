#include <stdlib.h>
#include <string.h>

#include <opusfile.h>

/* The reader's own view of a file: where each of its streams begins and where
 * the next packet does. The library is in this package, unchanged and of one
 * version. */
#include "internal.h"

#include "mpx_opus.h"
#include "mpx_opus_pages.h"

/* What a decoder needs to hear before a sample to give it right: 80 ms. */
#define PRE_ROLL 3840
/* The longest packet there is, 120 ms, of the most channels a file has. */
#define MAX_PACKET_SAMPLES 5760
#define MAX_CHANNELS 8
/* A file that says it is longer is damaged: over a hundred years. */
#define MAX_LENGTH ((int64_t)1 << 48)

/* A packet of nothing, which a decoder answers with silence or with the sound
 * before it fading out: 2.5 ms. */
#define FILLER_SAMPLES 120
#define FILLER_TOC 0xE0

typedef struct packet {
  size_t offset;
  size_t length;
  int32_t samples;
  /* Samples missing before it. */
  int64_t gap;
} packet;

typedef struct stream {
  OpusHead head;
  uint8_t *tags;
  size_t tags_length;
  size_t first_packet;
  /* Places are samples from its first one, the skipped counted: how many a
   * player skips, where the sound ends, and where the last packet does. */
  int64_t pre_skip;
  int64_t end;
  int64_t at;
} stream;

struct mpx_opus_editor {
  stream *streams;
  size_t stream_count;

  packet *packets;
  size_t packet_count;
  size_t packet_capacity;
  uint8_t *bytes;
  size_t length;
  size_t capacity;

  pages file;
};

mpx_opus_editor *mpx_opus_editor_create(void) {
  mpx_opus_editor *editor = calloc(1, sizeof *editor);
  if (editor != NULL) editor->file.page_samples = SAMPLE_RATE;
  return editor;
}

/* --- Taking packets out of a file ---------------------------------------- */

static int32_t keep_packet(mpx_opus_editor *editor, const uint8_t *bytes,
                           size_t length, int32_t samples, int64_t gap) {
  packet *kept;
  if (editor->packet_count == editor->packet_capacity) {
    const size_t capacity = editor->packet_capacity * 2 + 256;
    packet *grown = realloc(editor->packets, capacity * sizeof *grown);
    if (grown == NULL) return MPX_OPUS_ERR_MEMORY;
    editor->packets = grown;
    editor->packet_capacity = capacity;
  }
  if (editor->capacity - editor->length < length) {
    const size_t capacity = editor->capacity * 2 + length + 4096;
    uint8_t *grown = realloc(editor->bytes, capacity);
    if (grown == NULL) return MPX_OPUS_ERR_MEMORY;
    editor->bytes = grown;
    editor->capacity = capacity;
  }
  kept = &editor->packets[editor->packet_count++];
  kept->offset = editor->length;
  kept->length = length;
  kept->samples = samples;
  kept->gap = gap;
  memcpy(editor->bytes + editor->length, bytes, length);
  editor->length += length;
  return 0;
}

/* A packet of nothing for every stream of sound in a packet of head's. */
static int32_t keep_filler(mpx_opus_editor *editor, const OpusHead *head,
                           int64_t gap) {
  uint8_t bytes[2 * 255];
  int at = 0;
  int i;
  for (i = 1; i < head->stream_count; i++) {
    bytes[at++] = FILLER_TOC;
    bytes[at++] = 0; /* All but the last say how long they are. */
  }
  bytes[at++] = FILLER_TOC;
  return keep_packet(editor, bytes, (size_t)at, FILLER_SAMPLES, gap);
}

/* The packets of a stretch of one stream, as the reader comes to them. Places
 * are samples from the stream's first one, the skipped counted. */
typedef struct gathering {
  mpx_opus_editor *editor;
  const OggOpusLink *link;
  int link_index;
  int64_t to;
  /* Where the packet before ended. */
  int64_t at;
  int32_t error;
  int is_done;
} gathering;

/* In the decoder's place: keeps the packet and decodes nothing. */
static int gather(void *context, OpusMSDecoder *decoder, void *pcm,
                  const ogg_packet *op, int samples, int channels, int format,
                  int link_index) {
  gathering *it = context;
  int64_t start;
  int64_t gap;
  (void)decoder;
  (void)pcm;
  (void)channels;
  (void)format;
  if (it->is_done) return 0;
  if (link_index != it->link_index) {
    it->is_done = 1;
    return 0;
  }
  /* The place a damaged file gives can be any number. */
  start = (int64_t)((uint64_t)op->granulepos - (uint64_t)it->link->pcm_start -
                    (uint64_t)samples);
  if (start < it->at) start = it->at;
  if (start >= it->to) {
    it->is_done = 1;
    return 0;
  }
  gap = start - it->at;
  it->error = keep_packet(it->editor, op->packet, (size_t)op->bytes, samples,
                          gap);
  it->at = start + samples;
  it->is_done = it->error != 0 || it->at >= it->to;
  return 0;
}

static int32_t read_error(int status) {
  return status == OP_EFAULT ? MPX_OPUS_ERR_MEMORY : MPX_OPUS_ERR_CODEC;
}

/* Keeps the packets from about 80 ms before from up to to, or to the end of
 * the stream when it stops short. *at is where the first of them begins. */
static int32_t gather_stretch(mpx_opus_editor *editor, OggOpusFile *file,
                              int link_index, int64_t from, int64_t to,
                              int64_t *at) {
  const OggOpusLink *link = &file->links[link_index];
  const size_t first = editor->packet_count;
  const int64_t place = link->pcm_file_offset - link->head.pre_skip;
  gathering it;
  float *scratch;
  int status = op_pcm_seek(file, place + from);
  /* A place inside a missing stretch cannot be sought: read up to it. */
  if (status == OP_EBADLINK) status = op_pcm_seek(file, link->pcm_file_offset);
  if (status != 0) return read_error(status);

  it.editor = editor;
  it.link = link;
  it.link_index = link_index;
  it.to = to;
  it.at = (int64_t)((uint64_t)file->prev_packet_gp - (uint64_t)link->pcm_start);
  if (it.at < 0 || it.at > from) it.at = 0;
  it.error = 0;
  it.is_done = 0;
  *at = it.at;

  /* Room the library asks for; nothing is decoded into it. */
  scratch = calloc(MAX_PACKET_SAMPLES * MAX_CHANNELS, sizeof *scratch);
  if (scratch == NULL) return MPX_OPUS_ERR_MEMORY;
  op_set_decode_callback(file, gather, &it);
  while (!it.is_done) {
    status = op_read_float(file, scratch, MAX_PACKET_SAMPLES * MAX_CHANNELS,
                           NULL);
    if (status == 0) break;
    if (status < 0 && status != OP_HOLE && status != OP_EBADPACKET) {
      it.error = read_error(status);
      it.is_done = 1;
    }
  }
  op_set_decode_callback(file, NULL, NULL);
  free(scratch);
  if (editor->packet_count > first) *at += editor->packets[first].gap;
  return it.error;
}

/* Drops the packets from first on that are not needed to give what comes after
 * from: all that a decoder need not hear, or, is_continued, all that only a
 * decoder would. *at is where the first packet begins, before and after. */
static void drop_needless(mpx_opus_editor *editor, size_t first, int64_t from,
                          int is_continued, int64_t *at) {
  size_t kept = first;
  size_t i;
  int64_t start = *at;
  for (i = first; i < editor->packet_count && start < from; i++) {
    const packet *here = &editor->packets[i];
    const int64_t end = start + here->samples;
    const int64_t gap = i + 1 < editor->packet_count ? here[1].gap : 0;
    /* A reader counts what it skips by the samples it decodes: nothing may be
     * missing among them. */
    if (end <= from && (is_continued || i + 1 == editor->packet_count ||
                        end + gap <= from - PRE_ROLL ||
                        (gap > 0 && end < from))) {
      kept = i + 1;
      *at = end + gap;
    }
    start = end + gap;
  }
  if (kept == first) return;
  memmove(editor->packets + first, editor->packets + kept,
          (editor->packet_count - kept) * sizeof(packet));
  editor->packet_count -= kept - first;
}

/* --- Streams ------------------------------------------------------------- */

static uint8_t *write_tags(const OpusTags *tags, size_t *length) {
  const char *vendor = tags->vendor == NULL ? "" : tags->vendor;
  const size_t vendor_length = strlen(vendor);
  size_t size = 16 + vendor_length;
  uint8_t *bytes;
  uint8_t *at;
  int i;
  for (i = 0; i < tags->comments; i++) {
    size += 4 + (size_t)tags->comment_lengths[i];
  }
  bytes = malloc(size);
  if (bytes == NULL) return NULL;
  memcpy(bytes, "OpusTags", 8);
  put32(bytes + 8, (uint32_t)vendor_length);
  memcpy(bytes + 12, vendor, vendor_length);
  at = bytes + 12 + vendor_length;
  put32(at, (uint32_t)tags->comments);
  at += 4;
  for (i = 0; i < tags->comments; i++) {
    const size_t comment = (size_t)tags->comment_lengths[i];
    put32(at, (uint32_t)comment);
    memcpy(at + 4, tags->user_comments[i], comment);
    at += 4 + comment;
  }
  *length = size;
  return bytes;
}

static size_t write_head(const stream *it, uint8_t *bytes) {
  const OpusHead *head = &it->head;
  memcpy(bytes, "OpusHead", 8);
  bytes[8] = 1; /* version */
  bytes[9] = (uint8_t)head->channel_count;
  put16(bytes + 10, (uint32_t)it->pre_skip);
  put32(bytes + 12, head->input_sample_rate);
  put16(bytes + 16, (uint32_t)head->output_gain);
  bytes[18] = (uint8_t)head->mapping_family;
  if (head->mapping_family == 0) return 19;
  bytes[19] = (uint8_t)head->stream_count;
  bytes[20] = (uint8_t)head->coupled_count;
  memcpy(bytes + 21, head->mapping, (size_t)head->channel_count);
  return 21 + (size_t)head->channel_count;
}

/* Whether packets under one head can follow those under the other. */
static int can_follow(const OpusHead *one, const OpusHead *other) {
  return one->channel_count == other->channel_count &&
         one->stream_count == other->stream_count &&
         one->coupled_count == other->coupled_count &&
         one->mapping_family == other->mapping_family &&
         one->output_gain == other->output_gain &&
         memcmp(one->mapping, other->mapping, (size_t)one->channel_count) == 0;
}

static int32_t begin_stream(mpx_opus_editor *editor, const OggOpusLink *link,
                            stream **begun) {
  stream *it;
  stream *grown = realloc(editor->streams,
                          (editor->stream_count + 1) * sizeof *grown);
  if (grown == NULL) return MPX_OPUS_ERR_MEMORY;
  editor->streams = grown;
  it = &grown[editor->stream_count];
  memset(it, 0, sizeof *it);
  it->head = link->head;
  it->first_packet = editor->packet_count;
  it->tags = write_tags(&link->tags, &it->tags_length);
  if (it->tags == NULL) return MPX_OPUS_ERR_MEMORY;
  editor->stream_count++;
  *begun = it;
  return 0;
}

/* Puts a filler before the packet at index first. */
static int32_t keep_leading_filler(mpx_opus_editor *editor,
                                   const OpusHead *head, size_t first) {
  const int32_t error = keep_filler(editor, head, 0);
  packet filler;
  if (error != 0) return error;
  filler = editor->packets[editor->packet_count - 1];
  memmove(editor->packets + first + 1, editor->packets + first,
          (editor->packet_count - 1 - first) * sizeof filler);
  editor->packets[first] = filler;
  return 0;
}

/* Puts the samples from up to to of one stream of file at the end: as a stream
 * of its own, exact to the sample, or, is_continued, in the last stream there,
 * where the ends of whole packets are heard. */
static int32_t append_stretch(mpx_opus_editor *editor, OggOpusFile *file,
                              int link_index, int64_t from, int64_t to,
                              int is_continued) {
  const OggOpusLink *link = &file->links[link_index];
  const size_t first = editor->packet_count;
  const int64_t pre_skip = link->head.pre_skip;
  /* How far into the first packet the sound begins; negative when silence that
   * no packet holds comes before it. */
  int64_t lead = from - to;
  size_t i;
  int32_t error;
  stream *it;
  if (!is_continued) {
    if ((error = begin_stream(editor, link, &it)) != 0) return error;
  } else {
    it = &editor->streams[editor->stream_count - 1];
    if (!can_follow(&it->head, &link->head)) return MPX_OPUS_ERR_MISMATCHED;
  }

  if (from < to) {
    int64_t at;
    error = gather_stretch(editor, file, link_index, from + pre_skip,
                           to + pre_skip, &at);
    if (error != 0) return error;
    drop_needless(editor, first, from + pre_skip, is_continued, &at);
    if (editor->packet_count > first) {
      editor->packets[first].gap = 0;
      lead = from + pre_skip - at;
    }
  }

  if (is_continued) {
    /* Where what comes begins: after the last packet, and after the sound
     * where that is longer, for a stream that lost its end. */
    const int64_t start = it->end > it->at ? it->end : it->at;
    if (editor->packet_count == first) {
      it->end = start + to - from;
      return 0;
    }
    editor->packets[first].gap = start - it->at + (lead < 0 ? -lead : 0);
    it->end = start + (lead > 0 ? lead : 0) + to - from;
  } else {
    if (lead < 0 || editor->packet_count == first) {
      /* A stream begins with a packet, whatever it holds. */
      const int64_t silence = -lead;
      const int64_t gap = silence - FILLER_SAMPLES;
      if (editor->packet_count > first && gap > 0) {
        editor->packets[first].gap = gap;
      }
      error = keep_leading_filler(editor, &it->head, first);
      if (error != 0) return error;
      lead = gap < 0 ? -gap : 0;
    }
    it->pre_skip = lead;
    it->end = lead + to - from;
  }
  for (i = first; i < editor->packet_count; i++) {
    it->at += editor->packets[i].gap + editor->packets[i].samples;
  }
  return 0;
}

static OggOpusFile *open_file(const uint8_t *bytes, int64_t length,
                              int32_t *error) {
  int status = 0;
  OggOpusFile *file;
  *error = MPX_OPUS_ERR_UNREADABLE;
  if (length <= 0) return NULL;
  file = op_open_memory(bytes, (size_t)length, &status);
  if (file == NULL) {
    if (status == OP_EFAULT) *error = MPX_OPUS_ERR_MEMORY;
    return NULL;
  }
  if (op_pcm_total(file, -1) > MAX_LENGTH) {
    op_free(file);
    return NULL;
  }
  *error = 0;
  return file;
}

int32_t mpx_opus_editor_append(mpx_opus_editor *editor, const uint8_t *bytes,
                               int64_t length) {
  int32_t error;
  int i;
  OggOpusFile *file = open_file(bytes, length, &error);
  if (file == NULL) return error;
  for (i = 0; error == 0 && i < op_link_count(file); i++) {
    const int64_t samples = op_pcm_total(file, i);
    error = append_stretch(editor, file, i, 0, samples > 0 ? samples : 0,
                           editor->stream_count > 0);
  }
  op_free(file);
  return error;
}

int32_t mpx_opus_editor_append_range(mpx_opus_editor *editor,
                                     const uint8_t *bytes, int64_t length,
                                     int64_t start, int64_t end) {
  int32_t error;
  int64_t before = 0;
  int is_empty = 1;
  int i;
  OggOpusFile *file = open_file(bytes, length, &error);
  if (file == NULL) return error;
  if (end < 0) end = 0;
  for (i = 0; error == 0 && i < op_link_count(file); i++) {
    const int64_t samples = op_pcm_total(file, i);
    const int64_t from = start > before ? start - before : 0;
    const int64_t to = end - before < samples ? end - before : samples;
    if (from < to) {
      error = append_stretch(editor, file, i, from, to, 0);
      is_empty = 0;
    }
    if (samples > 0) before += samples;
  }
  op_free(file);
  return error == 0 && is_empty ? MPX_OPUS_ERR_EMPTY : error;
}

/* --- Writing ------------------------------------------------------------- */

static int32_t write_stream(mpx_opus_editor *editor, const stream *it,
                            size_t end, uint32_t serial) {
  uint8_t head[21 + 255];
  int64_t at = 0;
  size_t i;
  int32_t error = pages_begin(&editor->file, serial, head,
                              write_head(it, head), it->tags, it->tags_length);
  for (i = it->first_packet; error == 0 && i < end; i++) {
    const packet *here = &editor->packets[i];
    const int is_last = i + 1 == end && it->end <= it->at;
    if (here->gap > 0) {
      /* A page says where its last packet ends, so one that begins later than
       * the packets before it end leaves the gap where it is. */
      if ((error = pages_end_page(&editor->file)) != 0) break;
      at += here->gap;
    }
    at += here->samples;
    error = pages_add(&editor->file, editor->bytes + here->offset, here->length,
                      here->samples, is_last ? it->end : at, is_last);
  }
  if (error == 0 && it->end > it->at) {
    /* The end is missing: a packet of nothing says where it was. */
    const packet *filler;
    if ((error = keep_filler(editor, &it->head, 0)) != 0) return error;
    if ((error = pages_end_page(&editor->file)) != 0) return error;
    filler = &editor->packets[--editor->packet_count];
    error = pages_add(&editor->file, editor->bytes + filler->offset,
                      filler->length, filler->samples, it->end, 1);
  }
  return error;
}

int32_t mpx_opus_editor_finish(mpx_opus_editor *editor, uint32_t serial) {
  int32_t error = 0;
  size_t i;
  for (i = 0; error == 0 && i < editor->stream_count; i++) {
    const size_t end = i + 1 < editor->stream_count
                           ? editor->streams[i + 1].first_packet
                           : editor->packet_count;
    error = write_stream(editor, &editor->streams[i], end, serial + (uint32_t)i);
  }
  return error;
}

int64_t mpx_opus_editor_pending(const mpx_opus_editor *editor) {
  return (int64_t)editor->file.length;
}

void mpx_opus_editor_take(mpx_opus_editor *editor, uint8_t *bytes) {
  if (editor->file.length > 0) {
    memcpy(bytes, editor->file.bytes, editor->file.length);
  }
  editor->file.length = 0;
}

void mpx_opus_editor_destroy(mpx_opus_editor *editor) {
  size_t i;
  if (editor == NULL) return;
  for (i = 0; i < editor->stream_count; i++) free(editor->streams[i].tags);
  free(editor->streams);
  free(editor->packets);
  free(editor->bytes);
  pages_clear(&editor->file);
  free(editor);
}
