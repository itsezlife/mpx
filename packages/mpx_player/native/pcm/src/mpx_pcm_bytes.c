#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#include "mpx_pcm.h"

// How far past what is read the bytes are asked for, and how often: each asking
// is a message to Dart.
#define ASK_AHEAD (256 * 1024)
#define ASK_EVERY (64 * 1024)

// --- The bytes cache's reader ---

// `hbc_api` of http_bytes_cache.h, as far as it is used here. Its versions only
// append to the table.
typedef struct hbc_reader hbc_reader;

typedef struct {
  int32_t version;
  hbc_reader* (*reader_open)(const char* key);
  int64_t (*reader_length)(hbc_reader* reader, int32_t wait);
  int64_t (*reader_read)(hbc_reader* reader, int64_t offset, uint8_t* buffer,
                         int64_t length);
  void (*reader_set_priority)(hbc_reader* reader, int32_t priority);
  void (*reader_cancel)(hbc_reader* reader);
  void (*reader_close)(hbc_reader* reader);
  int64_t (*reader_available)(hbc_reader* reader, int64_t offset,
                              int64_t length);
} hbc_api;

enum { HBC_VERSION_WITH_AVAILABLE = 3 };

typedef struct {
  const hbc_api* api;
  hbc_reader* reader;
  int64_t length;
  // Where the bytes ahead were asked for last.
  int64_t asked_at;
  _Atomic int64_t missing;
} arriving_bytes;

static int64_t arriving_read(void* user, int64_t offset, uint8_t* bytes,
                             int64_t count) {
  arriving_bytes* from = (arriving_bytes*)user;
  if (offset >= from->length) return 0;
  if (count > from->length - offset) count = from->length - offset;
  const int asks = offset < from->asked_at ||
                   offset - from->asked_at >= ASK_EVERY ||
                   atomic_load(&from->missing) >= 0;
  const int64_t end = from->api->reader_available(from->reader, offset,
                                                  asks ? ASK_AHEAD : count);
  if (end < 0) return -1;
  if (asks) from->asked_at = offset;
  if (end <= offset) {
    atomic_store(&from->missing, offset);
    return MPX_PCM_WAITS;
  }
  atomic_store(&from->missing, -1);
  if (count > end - offset) count = end - offset;
  const int64_t read =
      from->api->reader_read(from->reader, offset, bytes, count);
  return read < 0 ? -1 : read;
}

static void arriving_close(void* user) {
  arriving_bytes* from = (arriving_bytes*)user;
  from->api->reader_close(from->reader);
  free(from);
}

int32_t mpx_pcm_bytes_open(const void* reader_api, const char* key,
                           int64_t length, mpx_pcm_bytes* bytes) {
  const hbc_api* api = (const hbc_api*)reader_api;
  if (api->version < HBC_VERSION_WITH_AVAILABLE) return 0;
  arriving_bytes* from = (arriving_bytes*)calloc(1, sizeof(arriving_bytes));
  if (from == NULL) return 0;
  from->api = api;
  from->length = length;
  from->asked_at = -ASK_EVERY;
  atomic_store(&from->missing, -1);
  from->reader = api->reader_open(key);
  if (from->reader == NULL) {
    free(from);
    return 0;
  }
  *bytes = (mpx_pcm_bytes){from, arriving_read, arriving_close, length};
  return 1;
}

int64_t mpx_pcm_bytes_missing(const void* user) {
  return atomic_load(&((const arriving_bytes*)user)->missing);
}

// --- Files of bare samples, for tests ---

typedef struct {
  mpx_pcm_bytes bytes;
  int64_t position;
  int32_t channels;
} bare_file;

static int64_t bare_read(void* user, float* samples, int64_t count) {
  bare_file* file = (bare_file*)user;
  const int64_t size = file->channels * (int64_t)sizeof(float);
  const int64_t left = file->bytes.length / size - file->position;
  if (count > left) count = left;
  int64_t done = 0;
  while (done < count * size) {
    const int64_t read = file->bytes.read(
        file->bytes.user, file->position * size + done,
        (uint8_t*)samples + done, count * size - done);
    if (read == MPX_PCM_WAITS && done >= size) break;
    if (read <= 0) return read;
    done += read;
  }
  // What is there of a sample's own bytes is read again with the rest.
  file->position += done / size;
  return done / size;
}

static int32_t bare_seek(void* user, int64_t position) {
  ((bare_file*)user)->position = position;
  return 0;
}

static void bare_close(void* user) {
  bare_file* file = (bare_file*)user;
  file->bytes.close(file->bytes.user);
  free(file);
}

int32_t mpx_pcm_file_bare(const mpx_pcm_bytes* bytes, int32_t channels,
                          mpx_pcm_file* file) {
  bare_file* bare = (bare_file*)calloc(1, sizeof(bare_file));
  if (bare == NULL) return 0;
  bare->bytes = *bytes;
  bare->channels = channels;
  *file = (mpx_pcm_file){bare,       bare_read, bare_seek,
                         bare_close, channels,
                         bytes->length / (channels * (int64_t)sizeof(float))};
  return 1;
}
