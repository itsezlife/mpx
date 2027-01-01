// The part every system shares: pieces of any size in, as many samples as were
// asked for out, from the file's zero on.
//
// Also compiled as C++, with the side of Windows.

#include "mpx_clip_sound.h"

#include <stdlib.h>
#include <string.h>

#include "mpx_clip_source.h"

struct mpx_clip_sound {
  mpx_clip_source* source;
  mpx_clip_piece piece;
  // How much of the piece was given.
  int64_t given;
  // Samples of each channel: silence still to give, or sound to leave out.
  int64_t silence;
  int64_t skipped;
  // What the source ended with: 1 while it goes on.
  int32_t state;
  int32_t detail;
  int32_t sample_rate;
  int32_t channels;
};

int32_t mpx_clip_sound_is_available(void) {
  return mpx_clip_source_is_available();
}

// Makes `piece` the next one, or sets `state` when there is none.
static void next_piece(mpx_clip_sound* sound) {
  sound->given = 0;
  sound->piece.count = 0;
  sound->state = mpx_clip_source_next(sound->source, &sound->piece, &sound->detail);
  if (sound->state != 1) sound->piece.count = 0;
}

mpx_clip_sound* mpx_clip_sound_open(const char* path, const char* mime_type,
                                    int64_t start, int64_t before,
                                    mpx_clip_sound_info* info) {
  memset(info, 0, sizeof(*info));
  info->duration = -1;
  mpx_clip_source* source = mpx_clip_source_open(path, mime_type, info);
  if (!source) return NULL;
  mpx_clip_sound* sound = (mpx_clip_sound*)calloc(1, sizeof(*sound));
  if (!sound) {
    mpx_clip_source_close(source);
    info->error = MPX_CLIP_SOUND_UNREADABLE;
    return NULL;
  }
  sound->source = source;
  // The first piece is decoded now: the rate and the channels of the decoded
  // sound may be others than the track's (HE-AAC).
  next_piece(sound);
  info->detail = sound->detail;
  if (sound->state == 1) {
    info->sample_rate = sound->piece.sample_rate;
    info->channels = sound->piece.channels;
    const int64_t rate = info->sample_rate;
    int64_t first = sound->piece.time;
    // A system that knows of the late start says about the same.
    if (first >= 0 && first < start / 2) first = start;
    if (first > 0) sound->silence = first * rate / 1000000;
    if (first < 0) {
      sound->skipped = -first * rate / 1000000;
    } else if (before > 0 && !mpx_clip_source_is_trimmed(source)) {
      sound->skipped = before * rate / 1000000;
    }
  }
  if (sound->state < 0) {
    info->error = sound->state;
  } else if (info->sample_rate <= 0 || info->channels <= 0) {
    info->error = MPX_CLIP_SOUND_UNREADABLE;
  }
  if (info->error) {
    mpx_clip_sound_close(sound);
    return NULL;
  }
  sound->sample_rate = info->sample_rate;
  sound->channels = info->channels;
  return sound;
}

static int64_t least(int64_t a, int64_t b) { return a < b ? a : b; }

int64_t mpx_clip_sound_read(mpx_clip_sound* sound, float* samples,
                            int64_t count) {
  const int32_t channels = sound->channels;
  int64_t done = 0;
  while (done < count) {
    float* to = samples + done * channels;
    if (sound->silence > 0) {
      const int64_t take = least(sound->silence, count - done);
      memset(to, 0, (size_t)(take * channels) * sizeof(float));
      sound->silence -= take;
      done += take;
      continue;
    }
    const int64_t left = sound->piece.count - sound->given;
    if (left == 0) {
      if (sound->state == 1) next_piece(sound);
      if (sound->state != 1) break;
      // Samples of two shapes cannot go out as one sound.
      if (sound->piece.sample_rate != sound->sample_rate ||
          sound->piece.channels != channels) {
        sound->piece.count = 0;
        sound->state = MPX_CLIP_SOUND_UNREADABLE;
        break;
      }
      continue;
    }
    if (sound->skipped > 0) {
      const int64_t take = least(sound->skipped, left);
      sound->skipped -= take;
      sound->given += take;
      continue;
    }
    const int64_t take = least(left, count - done);
    const float* from = sound->piece.samples + sound->given * channels;
    for (int64_t i = 0; i < take * channels; i++) {
      // A decoder goes over full scale on a loud file. The comparisons are so
      // that what is not a number becomes silence.
      const float sample = from[i];
      to[i] = sample >= -1 && sample <= 1 ? sample
              : sample > 1                ? 1.0f
              : sample < -1               ? -1.0f
                                          : 0.0f;
    }
    sound->given += take;
    done += take;
  }
  if (done == 0 && sound->state < 0) return sound->state;
  return done;
}

int32_t mpx_clip_sound_detail(const mpx_clip_sound* sound) {
  return sound->detail;
}

void mpx_clip_sound_close(void* address) {
  mpx_clip_sound* sound = (mpx_clip_sound*)address;
  if (!sound) return;
  mpx_clip_source_close(sound->source);
  free(sound);
}
