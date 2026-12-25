/* See mpx_animation.h for the contract. */
#include "mpx_animation.h"

#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include <vpx/vp8cx.h>
#include <vpx/vpx_encoder.h>

/* --- Tuning ----------------------------------------------------------------
 * Measured on 90 frames of 512 x 512: speed 4 takes two thirds of the time of
 * speed 2 for a tenth more bytes, and speed 5 is no faster. */
enum { SPEED = 4, LAG = 25, MAX_LEVELS = 13 };

/* The alpha is encoded better than the colour, for its edges are seen over
 * any ground: three quarters of the quantizer nearly halves their error for
 * an eighth more bytes, or a fifth where much of the picture is edge. */
static int alpha_quality(int quality) { return quality * 3 / 4; }

typedef struct {
  uint8_t *data;
  size_t size;
  int is_key;
} Packet;

/* One of the two streams. */
typedef struct {
  vpx_codec_ctx_t codec;
  int is_open;
  vpx_image_t image;
  int has_image;
  uint8_t *stats;
  size_t stats_size;
  Packet *packets;
  uint32_t count;
  /* The call under way, which may be on a thread of its own. */
  struct MpxAnimation *owner;
  const vpx_image_t *input;
  int32_t status;
} Stream;

/* A size of the pyramid the hidden colours are taken from. */
typedef struct {
  float *pixels; /* r, g, b, a */
  uint32_t w, h;
} Level;

struct MpxAnimation {
  uint32_t w, h, frame_rate, frame_count, threads;
  Stream streams[2]; /* colour, alpha */
  Level levels[MAX_LEVELS];
  int level_count;
  int quality;
  int in_pass, has_looked, has_ended;
  uint32_t added;
};

uint32_t mpx_animation_abi_version(void) { return MPX_ANIMATION_ABI_VERSION; }

/* --- Pixels ---------------------------------------------------------------- */

static float clamped(float v) { return v < 0 ? 0 : v > 255 ? 255 : v; }

/* Turns premultiplied pixels into straight colours, and gives those that are
 * not seen the colour of what is seen near them.
 *
 * Without that they would be black: a hard edge in the colour all around the
 * picture, which costs bytes, and bleeds into it, as the colour is stored at
 * half the size. Each level halves the one before by averages of premultiplied
 * pixels, so what is hidden has no weight; then, from the smallest on, a pixel
 * takes from the level above what it lacks itself. */
static void fill_hidden(MpxAnimation *h, const uint8_t *rgba) {
  Level *first = &h->levels[0];
  const size_t bytes = (size_t)first->w * first->h * 4;
  for (size_t i = 0; i < bytes; i++) first->pixels[i] = rgba[i];
  for (int l = 1; l < h->level_count; l++) {
    const Level *from = &h->levels[l - 1];
    Level *to = &h->levels[l];
    for (uint32_t y = 0; y < to->h; y++) {
      const uint32_t y0 = y * 2, y1 = y0 + 1 < from->h ? y0 + 1 : y0;
      for (uint32_t x = 0; x < to->w; x++) {
        const uint32_t x0 = x * 2, x1 = x0 + 1 < from->w ? x0 + 1 : x0;
        const float *a = from->pixels + ((size_t)y0 * from->w + x0) * 4;
        const float *b = from->pixels + ((size_t)y0 * from->w + x1) * 4;
        const float *c = from->pixels + ((size_t)y1 * from->w + x0) * 4;
        const float *d = from->pixels + ((size_t)y1 * from->w + x1) * 4;
        float *out = to->pixels + ((size_t)y * to->w + x) * 4;
        for (int i = 0; i < 4; i++) out[i] = (a[i] + b[i] + c[i] + d[i]) * 0.25f;
      }
    }
  }
  float *top = h->levels[h->level_count - 1].pixels;
  const float all = top[3];
  for (int i = 0; i < 3; i++) top[i] = all > 0 ? clamped(top[i] / all * 255) : 128;
  for (int l = h->level_count - 2; l >= 0; l--) {
    const Level *above = &h->levels[l + 1];
    Level *here = &h->levels[l];
    for (uint32_t y = 0; y < here->h; y++) {
      for (uint32_t x = 0; x < here->w; x++) {
        float *p = here->pixels + ((size_t)y * here->w + x) * 4;
        const float *u = above->pixels + ((size_t)(y / 2) * above->w + x / 2) * 4;
        const float alpha = p[3] / 255;
        /* Nothing for a pixel that is whole, and for a hint of one enough to
         * cover the rounding of its colour. */
        const float share = (1 - alpha) * 0.02f + 1e-9f;
        for (int i = 0; i < 3; i++) p[i] = clamped((p[i] + u[i] * share) / (alpha + share));
      }
    }
  }
}

/* BT.601 in the studio range, which is what a decoder takes a small video
 * without a colour description for, and what the streams say they are. */
static void write_colour(const MpxAnimation *h, vpx_image_t *to) {
  const Level *from = &h->levels[0];
  for (uint32_t y = 0; y < h->h; y++) {
    const float *p = from->pixels + (size_t)y * h->w * 4;
    uint8_t *row = to->planes[VPX_PLANE_Y] + (size_t)y * to->stride[VPX_PLANE_Y];
    for (uint32_t x = 0; x < h->w; x++, p += 4)
      row[x] = (uint8_t)(16.5f + 0.256788f * p[0] + 0.504129f * p[1] + 0.097906f * p[2]);
  }
  for (uint32_t y = 0; y < (h->h + 1) / 2; y++) {
    uint8_t *u = to->planes[VPX_PLANE_U] + (size_t)y * to->stride[VPX_PLANE_U];
    uint8_t *v = to->planes[VPX_PLANE_V] + (size_t)y * to->stride[VPX_PLANE_V];
    const uint32_t y0 = y * 2, y1 = y0 + 1 < h->h ? y0 + 1 : y0;
    for (uint32_t x = 0; x < (h->w + 1) / 2; x++) {
      const uint32_t x0 = x * 2, x1 = x0 + 1 < h->w ? x0 + 1 : x0;
      const float *a = from->pixels + ((size_t)y0 * h->w + x0) * 4;
      const float *b = from->pixels + ((size_t)y0 * h->w + x1) * 4;
      const float *c = from->pixels + ((size_t)y1 * h->w + x0) * 4;
      const float *d = from->pixels + ((size_t)y1 * h->w + x1) * 4;
      const float red = (a[0] + b[0] + c[0] + d[0]) * 0.25f;
      const float green = (a[1] + b[1] + c[1] + d[1]) * 0.25f;
      const float blue = (a[2] + b[2] + c[2] + d[2]) * 0.25f;
      u[x] = (uint8_t)(128.5f - 0.148223f * red - 0.290993f * green + 0.439216f * blue);
      v[x] = (uint8_t)(128.5f + 0.439216f * red - 0.367788f * green - 0.071427f * blue);
    }
  }
}

/* The whole range: a decoder takes this plane as it is. */
static void write_alpha(const MpxAnimation *h, const uint8_t *rgba, vpx_image_t *to) {
  for (uint32_t y = 0; y < h->h; y++) {
    uint8_t *row = to->planes[VPX_PLANE_Y] + (size_t)y * to->stride[VPX_PLANE_Y];
    for (uint32_t x = 0; x < h->w; x++) row[x] = rgba[((size_t)y * h->w + x) * 4 + 3];
  }
}

/* --- Streams --------------------------------------------------------------- */

static void drop_packets(Stream *s) {
  for (uint32_t i = 0; i < s->count; i++) free(s->packets[i].data);
  s->count = 0;
}

static void close_codec(Stream *s) {
  if (s->is_open) vpx_codec_destroy(&s->codec);
  s->is_open = 0;
}

static int32_t open_codec(MpxAnimation *h, Stream *s, int quality) {
  vpx_codec_iface_t *vp9 = vpx_codec_vp9_cx();
  vpx_codec_enc_cfg_t config;
  if (vpx_codec_enc_config_default(vp9, &config, 0) != VPX_CODEC_OK)
    return MPX_ANIMATION_INTERNAL;
  const int looks = quality == MPX_ANIMATION_LOOK;
  config.g_w = h->w;
  config.g_h = h->h;
  config.g_timebase.num = 1;
  config.g_timebase.den = (int)h->frame_rate;
  config.g_threads = h->threads;
  config.g_lag_in_frames = LAG;
  config.g_pass = looks ? VPX_RC_FIRST_PASS : VPX_RC_LAST_PASS;
  /* One quality throughout: the caller holds the size, which a rate control
   * only comes near to. */
  config.rc_end_usage = VPX_Q;
  config.rc_dropframe_thresh = 0;
  config.kf_max_dist = MPX_ANIMATION_MAX_FRAMES;
  if (looks) {
    s->stats_size = 0;
  } else {
    config.rc_twopass_stats_in.buf = s->stats;
    config.rc_twopass_stats_in.sz = s->stats_size;
  }
  if (vpx_codec_enc_init(&s->codec, vp9, &config, 0) != VPX_CODEC_OK)
    return MPX_ANIMATION_INTERNAL;
  s->is_open = 1;
  vpx_codec_ctx_t *codec = &s->codec;
  if (vpx_codec_control(codec, VP8E_SET_CPUUSED, SPEED) != VPX_CODEC_OK ||
      vpx_codec_control(codec, VP8E_SET_ENABLEAUTOALTREF, 1) != VPX_CODEC_OK ||
      vpx_codec_control(codec, VP8E_SET_CQ_LEVEL, looks ? 32 : quality) != VPX_CODEC_OK ||
      vpx_codec_control(codec, VP9E_SET_ROW_MT, 1) != VPX_CODEC_OK ||
      vpx_codec_control(codec, VP9E_SET_TILE_COLUMNS, 1) != VPX_CODEC_OK ||
      vpx_codec_control(codec, VP9E_SET_COLOR_SPACE, VPX_CS_BT_601) != VPX_CODEC_OK)
    return MPX_ANIMATION_INTERNAL;
  return MPX_ANIMATION_OK;
}

/* Takes what the encoder has ready; *out_any says whether it had anything. */
static int32_t take(MpxAnimation *h, Stream *s, int *out_any) {
  vpx_codec_iter_t at = NULL;
  const vpx_codec_cx_pkt_t *packet;
  while ((packet = vpx_codec_get_cx_data(&s->codec, &at)) != NULL) {
    *out_any = 1;
    if (packet->kind == VPX_CODEC_STATS_PKT) {
      const vpx_fixed_buf_t *stats = &packet->data.twopass_stats;
      uint8_t *grown = realloc(s->stats, s->stats_size + stats->sz);
      if (grown == NULL) return MPX_ANIMATION_INTERNAL;
      memcpy(grown + s->stats_size, stats->buf, stats->sz);
      s->stats = grown;
      s->stats_size += stats->sz;
    } else if (packet->kind == VPX_CODEC_CX_FRAME_PKT) {
      /* One packet a frame, hidden references inside of it. */
      if (s->count == h->frame_count) return MPX_ANIMATION_INTERNAL;
      uint8_t *data = malloc(packet->data.frame.sz);
      if (data == NULL) return MPX_ANIMATION_INTERNAL;
      memcpy(data, packet->data.frame.buf, packet->data.frame.sz);
      s->packets[s->count++] = (Packet){
          .data = data,
          .size = packet->data.frame.sz,
          .is_key = (packet->data.frame.flags & VPX_FRAME_IS_KEY) != 0,
      };
    }
  }
  return MPX_ANIMATION_OK;
}

/* Encodes the stream's input; without one, all that is still held back. */
static void *encode(void *argument) {
  Stream *s = argument;
  MpxAnimation *h = s->owner;
  int any;
  do {
    any = 0;
    s->status = vpx_codec_encode(&s->codec, s->input, h->added, 1, 0,
                                 VPX_DL_GOOD_QUALITY) == VPX_CODEC_OK
                    ? take(h, s, &any)
                    : MPX_ANIMATION_INTERNAL;
  } while (s->status == MPX_ANIMATION_OK && s->input == NULL && any);
  return NULL;
}

/* Both streams at once: the alpha on a thread of its own, or after the colour
 * where there is none to be had. */
static int32_t encode_both(MpxAnimation *h, int has_input) {
  for (int i = 0; i < 2; i++) h->streams[i].input = has_input ? &h->streams[i].image : NULL;
  pthread_t thread;
  const int apart = pthread_create(&thread, NULL, encode, &h->streams[1]) == 0;
  encode(&h->streams[0]);
  if (apart) {
    pthread_join(thread, NULL);
  } else {
    encode(&h->streams[1]);
  }
  return h->streams[0].status != MPX_ANIMATION_OK ? h->streams[0].status : h->streams[1].status;
}

/* --- The ABI --------------------------------------------------------------- */

int32_t mpx_animation_open(uint32_t width, uint32_t height, uint32_t frame_rate,
                           uint32_t frame_count, uint32_t threads, MpxAnimation **out_handle) {
  if (out_handle == NULL) return MPX_ANIMATION_INVALID_ARGUMENT;
  *out_handle = NULL;
  if (width == 0 || width > MPX_ANIMATION_MAX_EDGE || height == 0 ||
      height > MPX_ANIMATION_MAX_EDGE || frame_rate == 0 ||
      frame_rate > MPX_ANIMATION_MAX_FRAME_RATE || frame_count == 0 ||
      frame_count > MPX_ANIMATION_MAX_FRAMES || threads == 0 || threads > 16)
    return MPX_ANIMATION_INVALID_ARGUMENT;
  MpxAnimation *h = calloc(1, sizeof(*h));
  if (h == NULL) return MPX_ANIMATION_INTERNAL;
  h->w = width;
  h->h = height;
  h->frame_rate = frame_rate;
  h->frame_count = frame_count;
  h->threads = threads;
  int whole = 1;
  for (uint32_t w = width, ht = height; whole; w = (w + 1) / 2, ht = (ht + 1) / 2) {
    Level *level = &h->levels[h->level_count++];
    level->w = w;
    level->h = ht;
    level->pixels = malloc((size_t)w * ht * 4 * sizeof(float));
    whole = level->pixels != NULL;
    if (w == 1 && ht == 1) break;
  }
  for (int i = 0; i < 2 && whole; i++) {
    Stream *s = &h->streams[i];
    s->owner = h;
    s->packets = calloc(frame_count, sizeof(Packet));
    s->has_image = vpx_img_alloc(&s->image, VPX_IMG_FMT_I420, width, height, 32) != NULL;
    whole = s->packets != NULL && s->has_image;
  }
  if (!whole) {
    mpx_animation_free(h);
    return MPX_ANIMATION_INTERNAL;
  }
  vpx_image_t *alpha = &h->streams[1].image;
  for (int plane = VPX_PLANE_U; plane <= VPX_PLANE_V; plane++)
    memset(alpha->planes[plane], 128, (size_t)alpha->stride[plane] * ((height + 1) / 2));
  *out_handle = h;
  return MPX_ANIMATION_OK;
}

int32_t mpx_animation_begin(MpxAnimation *h, int32_t quality) {
  if (h == NULL || (quality != MPX_ANIMATION_LOOK && (quality < MPX_ANIMATION_BEST_QUALITY ||
                                                      quality > MPX_ANIMATION_WORST_QUALITY)))
    return MPX_ANIMATION_INVALID_ARGUMENT;
  if (quality != MPX_ANIMATION_LOOK && !h->has_looked) return MPX_ANIMATION_OUT_OF_ORDER;
  if (quality == MPX_ANIMATION_LOOK) h->has_looked = 0;
  h->quality = quality;
  h->added = 0;
  h->in_pass = h->has_ended = 0;
  for (int i = 0; i < 2; i++) {
    Stream *s = &h->streams[i];
    close_codec(s);
    drop_packets(s);
    const int own = i == 1 && quality != MPX_ANIMATION_LOOK ? alpha_quality(quality) : quality;
    const int32_t status = open_codec(h, s, own);
    if (status != MPX_ANIMATION_OK) return status;
  }
  h->in_pass = 1;
  return MPX_ANIMATION_OK;
}

int32_t mpx_animation_add(MpxAnimation *h, const uint8_t *rgba) {
  if (h == NULL || rgba == NULL) return MPX_ANIMATION_INVALID_ARGUMENT;
  if (!h->in_pass || h->added == h->frame_count) return MPX_ANIMATION_OUT_OF_ORDER;
  fill_hidden(h, rgba);
  write_colour(h, &h->streams[0].image);
  write_alpha(h, rgba, &h->streams[1].image);
  const int32_t status = encode_both(h, 1);
  h->added++;
  if (status != MPX_ANIMATION_OK) h->in_pass = 0;
  return status;
}

size_t mpx_animation_bytes(const MpxAnimation *h) {
  size_t bytes = 0;
  if (h == NULL) return 0;
  for (int i = 0; i < 2; i++)
    for (uint32_t p = 0; p < h->streams[i].count; p++) bytes += h->streams[i].packets[p].size;
  return bytes;
}

uint32_t mpx_animation_ready(const MpxAnimation *h) {
  if (h == NULL) return 0;
  const uint32_t colour = h->streams[0].count, alpha = h->streams[1].count;
  return colour < alpha ? colour : alpha;
}

int32_t mpx_animation_end(MpxAnimation *h) {
  if (h == NULL) return MPX_ANIMATION_INVALID_ARGUMENT;
  if (!h->in_pass || h->added != h->frame_count) return MPX_ANIMATION_OUT_OF_ORDER;
  h->in_pass = 0;
  const int32_t status = encode_both(h, 0);
  for (int i = 0; i < 2; i++) close_codec(&h->streams[i]);
  if (status != MPX_ANIMATION_OK) return status;
  if (h->quality == MPX_ANIMATION_LOOK) {
    h->has_looked = 1;
    return MPX_ANIMATION_OK;
  }
  /* The two are written side by side, so each frame needs both. */
  for (int i = 0; i < 2; i++)
    if (h->streams[i].count != h->frame_count) return MPX_ANIMATION_INTERNAL;
  h->has_ended = 1;
  return MPX_ANIMATION_OK;
}

int32_t mpx_animation_packet(const MpxAnimation *h, uint32_t frame, uint32_t alpha,
                             const uint8_t **out_data, size_t *out_size, uint32_t *out_is_key) {
  if (h == NULL || frame >= h->frame_count || alpha > 1 || out_data == NULL || out_size == NULL ||
      out_is_key == NULL)
    return MPX_ANIMATION_INVALID_ARGUMENT;
  if (!h->has_ended) return MPX_ANIMATION_OUT_OF_ORDER;
  const Packet *packet = &h->streams[alpha].packets[frame];
  *out_data = packet->data;
  *out_size = packet->size;
  *out_is_key = (uint32_t)packet->is_key;
  return MPX_ANIMATION_OK;
}

void mpx_animation_free(MpxAnimation *h) {
  if (h == NULL) return;
  for (int i = 0; i < 2; i++) {
    Stream *s = &h->streams[i];
    close_codec(s);
    drop_packets(s);
    free(s->packets);
    free(s->stats);
    if (s->has_image) vpx_img_free(&s->image);
  }
  for (int l = 0; l < h->level_count; l++) free(h->levels[l].pixels);
  free(h);
}
