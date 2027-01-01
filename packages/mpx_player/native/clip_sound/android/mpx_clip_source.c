// The side of Android: a media extractor and the codec of the sound track, by
// their C interface.

#include <errno.h>
#include <fcntl.h>
#include <media/NdkMediaCodec.h>
#include <media/NdkMediaExtractor.h>
#include <media/NdkMediaFormat.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "mpx_clip_source.h"

// `AudioFormat.ENCODING_*`.
#define ENCODING_INT16 2
#define ENCODING_FLOAT 4

// How long the codec is waited for at a time, in microseconds, and how many
// times in a row it may have neither taken nor given anything: ten seconds, and
// then it is stuck.
#define WAIT 10000
#define MOST_WAITS 1000

struct mpx_clip_source {
  int file;
  AMediaExtractor* extractor;
  AMediaCodec* codec;
  float* samples;
  size_t capacity;
  int32_t sample_rate;
  int32_t channels;
  int32_t encoding;
  bool is_trimmed;
  bool is_fed;
  bool is_done;
};

int32_t mpx_clip_source_is_available(void) { return 1; }

static mpx_clip_source* refuse(mpx_clip_source* source,
                               mpx_clip_sound_info* info, int32_t error,
                               int32_t detail) {
  info->error = error;
  info->detail = detail;
  mpx_clip_source_close(source);
  return NULL;
}

static void read_shape(mpx_clip_source* source) {
  AMediaFormat* format = AMediaCodec_getOutputFormat(source->codec);
  if (!format) return;
  AMediaFormat_getInt32(format, AMEDIAFORMAT_KEY_SAMPLE_RATE,
                        &source->sample_rate);
  AMediaFormat_getInt32(format, AMEDIAFORMAT_KEY_CHANNEL_COUNT,
                        &source->channels);
  source->encoding = ENCODING_INT16;
  // The name has a constant only from API 28 on.
  AMediaFormat_getInt32(format, "pcm-encoding", &source->encoding);
  AMediaFormat_delete(format);
}

mpx_clip_source* mpx_clip_source_open(const char* path, const char* mime_type,
                                      mpx_clip_sound_info* info) {
  // The extractor looks at the bytes.
  (void)mime_type;
  mpx_clip_source* source = calloc(1, sizeof(*source));
  if (!source) return refuse(NULL, info, MPX_CLIP_SOUND_UNREADABLE, ENOMEM);
  source->file = open(path, O_RDONLY | O_CLOEXEC);
  struct stat about;
  if (source->file < 0 || fstat(source->file, &about) != 0) {
    return refuse(source, info, MPX_CLIP_SOUND_UNREADABLE, errno);
  }
  source->extractor = AMediaExtractor_new();
  if (!source->extractor) {
    return refuse(source, info, MPX_CLIP_SOUND_UNREADABLE, ENOMEM);
  }
  media_status_t status = AMediaExtractor_setDataSourceFd(
      source->extractor, source->file, 0, about.st_size);
  if (status != AMEDIA_OK) {
    return refuse(source, info, MPX_CLIP_SOUND_UNREADABLE, status);
  }

  AMediaFormat* format = NULL;
  const char* type = NULL;
  const size_t tracks = AMediaExtractor_getTrackCount(source->extractor);
  for (size_t i = 0; i < tracks && !format; i++) {
    AMediaFormat* track = AMediaExtractor_getTrackFormat(source->extractor, i);
    if (track && AMediaFormat_getString(track, AMEDIAFORMAT_KEY_MIME, &type) &&
        strncmp(type, "audio/", 6) == 0) {
      AMediaExtractor_selectTrack(source->extractor, i);
      format = track;
    } else if (track) {
      AMediaFormat_delete(track);
    }
  }
  if (!format) {
    return tracks == 0 ? refuse(source, info, MPX_CLIP_SOUND_UNREADABLE, 0)
                       : refuse(source, info, MPX_CLIP_SOUND_NO_SOUND, 0);
  }
  AMediaFormat_getInt32(format, AMEDIAFORMAT_KEY_SAMPLE_RATE,
                        &info->sample_rate);
  AMediaFormat_getInt32(format, AMEDIAFORMAT_KEY_CHANNEL_COUNT,
                        &info->channels);
  int64_t duration = 0;
  if (AMediaFormat_getInt64(format, AMEDIAFORMAT_KEY_DURATION, &duration) &&
      duration > 0) {
    info->duration = duration;
  }

  // The codec leaves out what the extractor tells it to. An older one reads no
  // edit list and tells nothing.
  int32_t delay = 0;
  source->is_trimmed =
      AMediaFormat_getInt32(format, "encoder-delay", &delay) && delay > 0;

  // The text of the type is the format's.
  source->codec = AMediaCodec_createDecoderByType(type);
  if (!source->codec) {
    AMediaFormat_delete(format);
    return refuse(source, info, MPX_CLIP_SOUND_UNSUPPORTED, 0);
  }
  status = AMediaCodec_configure(source->codec, format, NULL, NULL, 0);
  AMediaFormat_delete(format);
  if (status == AMEDIA_OK) status = AMediaCodec_start(source->codec);
  if (status != AMEDIA_OK) {
    return refuse(source, info, MPX_CLIP_SOUND_UNSUPPORTED, status);
  }
  read_shape(source);
  return source;
}

// Gives the codec the next sample of the file, or tells it that there is none.
// 1 when it took something, 0 when it had no room, or an error.
static int32_t feed(mpx_clip_source* source, int32_t* detail) {
  const ssize_t index = AMediaCodec_dequeueInputBuffer(source->codec, 0);
  if (index == AMEDIACODEC_INFO_TRY_AGAIN_LATER) return 0;
  size_t room = 0;
  uint8_t* to =
      index < 0 ? NULL
                : AMediaCodec_getInputBuffer(source->codec, index, &room);
  if (!to) {
    *detail = (int32_t)index;
    return MPX_CLIP_SOUND_UNREADABLE;
  }
  const ssize_t size =
      AMediaExtractor_readSampleData(source->extractor, to, room);
  media_status_t status;
  if (size < 0) {
    source->is_fed = true;
    status = AMediaCodec_queueInputBuffer(
        source->codec, index, 0, 0, 0, AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM);
  } else {
    const int64_t time = AMediaExtractor_getSampleTime(source->extractor);
    status = AMediaCodec_queueInputBuffer(source->codec, index, 0, size,
                                          (uint64_t)time, 0);
    AMediaExtractor_advance(source->extractor);
  }
  if (status == AMEDIA_OK) return 1;
  *detail = status;
  return MPX_CLIP_SOUND_UNREADABLE;
}

// Makes floats of what the codec gave; how many, or an error.
static int64_t take(mpx_clip_source* source, const uint8_t* from,
                    size_t bytes) {
  const size_t width =
      source->encoding == ENCODING_FLOAT ? sizeof(float) : sizeof(int16_t);
  if (source->channels <= 0 || (source->encoding != ENCODING_FLOAT &&
                                source->encoding != ENCODING_INT16)) {
    return MPX_CLIP_SOUND_UNREADABLE;
  }
  const size_t count = bytes / width;
  if (count > source->capacity) {
    float* larger = realloc(source->samples, count * sizeof(float));
    if (!larger) return MPX_CLIP_SOUND_UNREADABLE;
    source->samples = larger;
    source->capacity = count;
  }
  if (source->encoding == ENCODING_FLOAT) {
    memcpy(source->samples, from, count * sizeof(float));
  } else {
    const int16_t* samples = (const int16_t*)from;
    for (size_t i = 0; i < count; i++) {
      source->samples[i] = (float)samples[i] / 32768.0f;
    }
  }
  return (int64_t)(count / (size_t)source->channels);
}

int32_t mpx_clip_source_next(mpx_clip_source* source, mpx_clip_piece* piece,
                             int32_t* detail) {
  int waits = 0;
  while (!source->is_done) {
    bool is_moving = false;
    while (!source->is_fed) {
      const int32_t fed = feed(source, detail);
      if (fed < 0) return fed;
      if (fed == 0) break;
      is_moving = true;
    }
    AMediaCodecBufferInfo about;
    const ssize_t index =
        AMediaCodec_dequeueOutputBuffer(source->codec, &about, WAIT);
    if (index == AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED) {
      read_shape(source);
      continue;
    }
    if (index == AMEDIACODEC_INFO_OUTPUT_BUFFERS_CHANGED) continue;
    if (index == AMEDIACODEC_INFO_TRY_AGAIN_LATER) {
      waits = is_moving ? 0 : waits + 1;
      if (waits < MOST_WAITS) continue;
      *detail = ETIMEDOUT;
      return MPX_CLIP_SOUND_UNREADABLE;
    }
    if (index < 0) {
      *detail = (int32_t)index;
      return MPX_CLIP_SOUND_UNREADABLE;
    }
    waits = 0;
    if (about.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM) {
      source->is_done = true;
    }
    int64_t count = 0;
    size_t size = 0;
    const uint8_t* bytes =
        AMediaCodec_getOutputBuffer(source->codec, index, &size);
    if (bytes && about.size > 0) {
      count = take(source, bytes + about.offset, (size_t)about.size);
    }
    AMediaCodec_releaseOutputBuffer(source->codec, index, false);
    if (count < 0) return (int32_t)count;
    if (count == 0) continue;
    piece->samples = source->samples;
    piece->count = count;
    piece->time = about.presentationTimeUs;
    piece->sample_rate = source->sample_rate;
    piece->channels = source->channels;
    return 1;
  }
  return 0;
}

int32_t mpx_clip_source_is_trimmed(const mpx_clip_source* source) {
  return source->is_trimmed;
}

void mpx_clip_source_close(mpx_clip_source* source) {
  if (!source) return;
  if (source->codec) {
    AMediaCodec_stop(source->codec);
    AMediaCodec_delete(source->codec);
  }
  if (source->extractor) AMediaExtractor_delete(source->extractor);
  if (source->file >= 0) close(source->file);
  free(source->samples);
  free(source);
}
