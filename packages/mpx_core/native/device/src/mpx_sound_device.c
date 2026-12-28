#include "mpx_sound_device.h"

#include <stdlib.h>
#include <string.h>

// Only devices and decoders: no encoder, graph or engine of the library.
#define MA_API static
#define MA_NO_ENCODING
#define MA_NO_GENERATION
#define MA_NO_RESOURCE_MANAGER
#define MA_NO_NODE_GRAPH
#define MA_NO_ENGINE
#define MA_ENABLE_ONLY_SPECIFIC_BACKENDS
#define MA_ENABLE_WASAPI
#define MA_ENABLE_DSOUND
#define MA_ENABLE_WINMM
#define MA_ENABLE_PULSEAUDIO
#define MA_ENABLE_ALSA
#define MA_ENABLE_COREAUDIO
#define MA_ENABLE_NULL
#define MINIAUDIO_IMPLEMENTATION
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "miniaudio.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

#define CHANNELS 2
#define MIX_FRAMES 512
#define INPUT_FRAMES (MPX_SOUND_RATE * 2)

// --- Sources ---

enum { SLOT_FREE, SLOT_LIVE, SLOT_ENDED };

#define NO_CHANGE UINT64_MAX

typedef struct {
  // Held by whoever reads or writes the plain fields below. The device's
  // thread only tries: a slot held by another is left out of one mix rather
  // than waited for. So a slot is held only when its source comes or goes,
  // and never just to look at it.
  volatile ma_uint32 busy;
  volatile ma_uint32 state;
  volatile ma_uint64 id;
  // The gain asked for (see pack_change).
  volatile ma_uint64 change;
  mpx_sound_read_fn read;
  void* user;
  float* samples;
  int64_t length;
  int64_t position;
  int32_t channels;
  float gain;
  float target;
  float step;
  int32_t ramp;
  int32_t ends;
} source_slot;

// --- Messages ---

// `Dart_CObject` of Dart's dart_native_api.h, as far as it is used here. Its
// layout is part of Dart's stable native interface.
typedef struct dart_message {
  int32_t type;
  union {
    int64_t as_int64;
    struct {
      intptr_t length;
      struct dart_message** values;
    } as_array;
    // As large as the largest one there.
    void* room[5];
  } value;
} dart_message;

enum { DART_INT64 = 3, DART_ARRAY = 6 };

// --- The layer ---

typedef enum {
  JOB_OPEN,
  JOB_CLOSE,
  JOB_LIST,
  JOB_LOSE,
  JOB_STALL,
  JOB_QUIT
} job_type;

typedef struct job {
  struct job* next;
  job_type type;
  int32_t kind;
  int64_t request;
  int32_t milliseconds;
  char id[MPX_SOUND_ID_SIZE];
} job;

typedef struct {
  char id[MPX_SOUND_ID_SIZE];
  char name[MPX_SOUND_NAME_SIZE];
  int32_t is_default;
} listed_device;

typedef struct {
  mpx_sound_layer* layer;
  int32_t kind;
  ma_device device;
  int32_t is_open;
  // Counts the opens, to tell the loss of this device from that of the one
  // before.
  volatile ma_uint32 opened;
  // Whether the layer itself stops the device now, so that its stop is no
  // loss.
  volatile ma_uint32 closing;
  // What its buffer holds, in frames at MPX_SOUND_RATE.
  volatile ma_uint32 held;
} open_device;

struct mpx_sound_layer {
  int32_t backend;
  mpx_sound_post_fn post;
  int64_t port;

  ma_thread thread;
  ma_semaphore wake;
  // Guards the jobs, the numbers and the list. Never taken by a device.
  ma_mutex mutex;
  job* first;
  job* last;
  int64_t next_request;
  int64_t next_source;
  listed_device* listed[2];
  int32_t listed_count[2];

  // Only the layer's thread touches these.
  ma_context context;
  int32_t has_context;
  open_device devices[2];

  source_slot slots[MPX_SOUND_SOURCES];
  ma_pcm_rb recorded;
};

static void report(mpx_sound_layer* layer, int32_t type, int64_t a, int64_t b) {
  dart_message numbers[3];
  dart_message* values[3];
  const int64_t parts[3] = {type, a, b};
  for (int i = 0; i < 3; i++) {
    numbers[i].type = DART_INT64;
    numbers[i].value.as_int64 = parts[i];
    values[i] = &numbers[i];
  }
  dart_message message;
  message.type = DART_ARRAY;
  message.value.as_array.length = 3;
  message.value.as_array.values = values;
  layer->post(layer->port, &message);
}

// --- Mixing ---

static int try_hold(source_slot* slot) {
  return ma_atomic_exchange_32(&slot->busy, 1) == 0;
}

static void hold(source_slot* slot) {
  while (!try_hold(slot)) ma_yield();
}

static void let_go(source_slot* slot) { ma_atomic_store_32(&slot->busy, 0); }

static ma_uint64 pack_change(float gain, int32_t frames, int32_t ends) {
  ma_uint32 bits;
  memcpy(&bits, &gain, sizeof(bits));
  return ((ma_uint64)bits << 32) | ((ma_uint64)(frames & 0x7fffffff) << 1) |
         (ends != 0);
}

static void take_change(source_slot* slot) {
  const ma_uint64 change = ma_atomic_exchange_64(&slot->change, NO_CHANGE);
  if (change == NO_CHANGE) return;
  const ma_uint32 bits = (ma_uint32)(change >> 32);
  memcpy(&slot->target, &bits, sizeof(bits));
  slot->ramp = (int32_t)((change >> 1) & 0x7fffffff);
  slot->ends = (int32_t)(change & 1);
  if (slot->ramp > 0) {
    slot->step = (slot->target - slot->gain) / (float)slot->ramp;
  } else {
    slot->gain = slot->target;
  }
}

static int32_t read_samples(source_slot* slot, float* out, int32_t frames) {
  const int64_t left = slot->length - slot->position;
  if (left <= 0) return -1;
  const int32_t count = left < frames ? (int32_t)left : frames;
  const float* from = slot->samples + slot->position * slot->channels;
  for (int32_t i = 0; i < count; i++) {
    out[i * 2] = from[i * slot->channels];
    out[i * 2 + 1] = from[i * slot->channels + slot->channels - 1];
  }
  slot->position += count;
  return count;
}

// Adds the next frames of a held, live slot to `out`. Returns 0 at its end.
static int mix_slot(source_slot* slot, float* out, int32_t frames) {
  float block[MIX_FRAMES * CHANNELS];
  take_change(slot);
  while (frames > 0) {
    if (slot->ends && slot->ramp == 0) return 0;
    const int32_t want = frames < MIX_FRAMES ? frames : MIX_FRAMES;
    const int32_t got = slot->read != NULL
                            ? slot->read(slot->user, block, want)
                            : read_samples(slot, block, want);
    if (got < 0) return 0;
    for (int32_t i = 0; i < want; i++) {
      if (slot->ramp > 0) {
        slot->gain += slot->step;
        if (--slot->ramp == 0) slot->gain = slot->target;
      }
      if (i >= got) continue;
      out[i * 2] += block[i * 2] * slot->gain;
      out[i * 2 + 1] += block[i * 2 + 1] * slot->gain;
    }
    out += want * CHANNELS;
    frames -= want;
  }
  return 1;
}

static void mix(mpx_sound_layer* layer, float* out, int32_t frames) {
  for (int i = 0; i < MPX_SOUND_SOURCES; i++) {
    source_slot* slot = &layer->slots[i];
    if (!try_hold(slot)) continue;
    int64_t ended = 0;
    if (ma_atomic_load_32(&slot->state) == SLOT_LIVE &&
        !mix_slot(slot, out, frames)) {
      // Its samples are freed by whoever takes the slot next: not here.
      ma_atomic_store_32(&slot->state, SLOT_ENDED);
      ended = (int64_t)ma_atomic_load_64(&slot->id);
    }
    let_go(slot);
    if (ended != 0) report(layer, MPX_SOUND_EVENT_SOURCE_ENDED, ended, 0);
  }
}

// --- Devices ---

static void on_output(ma_device* device, void* out, const void* in,
                      ma_uint32 frames) {
  (void)in;
  const open_device* self = (const open_device*)device->pUserData;
  mix(self->layer, (float*)out, (int32_t)frames);
}

static void on_input(ma_device* device, void* out, const void* in,
                     ma_uint32 frames) {
  (void)out;
  mpx_sound_layer* layer = ((open_device*)device->pUserData)->layer;
  const float* from = (const float*)in;
  // Full only when nobody has read for two seconds; what comes then is lost.
  while (frames > 0) {
    ma_uint32 count = frames;
    void* to = NULL;
    if (ma_pcm_rb_acquire_write(&layer->recorded, &count, &to) != MA_SUCCESS ||
        count == 0) {
      break;
    }
    memcpy(to, from, count * sizeof(float));
    ma_pcm_rb_commit_write(&layer->recorded, count);
    from += count;
    frames -= count;
  }
  report(layer, MPX_SOUND_EVENT_INPUT_READY, 0, 0);
}

static void on_notice(const ma_device_notification* notice) {
  open_device* self = (open_device*)notice->pDevice->pUserData;
  const int is_output = self->kind == MPX_SOUND_OUTPUT;
  switch (notice->type) {
    case ma_device_notification_type_stopped:
      if (ma_atomic_load_32(&self->closing)) return;
      report(self->layer,
           is_output ? MPX_SOUND_EVENT_OUTPUT_LOST : MPX_SOUND_EVENT_INPUT_LOST,
           ma_atomic_load_32(&self->opened), 0);
      break;
    case ma_device_notification_type_rerouted:
      if (is_output) report(self->layer, MPX_SOUND_EVENT_OUTPUT_MOVED, 0, 0);
      break;
    default:
      break;
  }
}

static const char kHex[] = "0123456789abcdef";

// An id as text: the bytes the system's API uses, without the zeros behind.
static void write_id(const ma_device_id* id, char* out) {
  const unsigned char* bytes = (const unsigned char*)id;
  size_t size = sizeof(*id);
  while (size > 0 && bytes[size - 1] == 0) size--;
  if (size == 0) size = 1;
  if (size > (MPX_SOUND_ID_SIZE - 1) / 2) size = (MPX_SOUND_ID_SIZE - 1) / 2;
  for (size_t i = 0; i < size; i++) {
    out[i * 2] = kHex[bytes[i] >> 4];
    out[i * 2 + 1] = kHex[bytes[i] & 15];
  }
  out[size * 2] = 0;
}

static int read_id(const char* text, ma_device_id* id) {
  unsigned char* bytes = (unsigned char*)id;
  const size_t size = strlen(text) / 2;
  memset(id, 0, sizeof(*id));
  if (size == 0 || size > sizeof(*id) || strlen(text) % 2 != 0) return 0;
  for (size_t i = 0; i < size * 2; i++) {
    const char* digit = strchr(kHex, text[i]);
    if (digit == NULL) return 0;
    bytes[i / 2] = (unsigned char)(bytes[i / 2] << 4 | (digit - kHex));
  }
  return 1;
}

static int ensure_context(mpx_sound_layer* layer) {
  if (layer->has_context) return 1;
  // Without the silent one in the list: a machine with no sound has to say so.
  static const ma_backend system[] = {
      ma_backend_wasapi,     ma_backend_dsound, ma_backend_winmm,
      ma_backend_pulseaudio, ma_backend_alsa,   ma_backend_coreaudio,
  };
  static const ma_backend silent[] = {ma_backend_null};
  const int is_silent = layer->backend == MPX_SOUND_BACKEND_SILENT;
  layer->has_context =
      ma_context_init(is_silent ? silent : system,
                      is_silent ? 1 : sizeof(system) / sizeof(system[0]), NULL,
                      &layer->context) == MA_SUCCESS;
  return layer->has_context;
}

static void close_device(open_device* self) {
  if (!self->is_open) return;
  ma_atomic_store_32(&self->closing, 1);
  ma_device_uninit(&self->device);
  ma_atomic_store_32(&self->held, 0);
  self->is_open = 0;
  ma_atomic_store_32(&self->closing, 0);
}

static int start_device(open_device* self, const ma_device_id* id) {
  const int is_output = self->kind == MPX_SOUND_OUTPUT;
  ma_device_config config = ma_device_config_init(
      is_output ? ma_device_type_playback : ma_device_type_capture);
  config.sampleRate = MPX_SOUND_RATE;
  config.dataCallback = is_output ? on_output : on_input;
  config.notificationCallback = on_notice;
  config.pUserData = self;
  config.playback.format = ma_format_f32;
  config.playback.channels = CHANNELS;
  config.playback.pDeviceID = id;
  config.capture.format = ma_format_f32;
  config.capture.channels = 1;
  config.capture.pDeviceID = id;
  if (ma_device_init(&self->layer->context, &config, &self->device) !=
      MA_SUCCESS) {
    return 0;
  }
  self->is_open = 1;
  if (is_output && self->device.playback.internalSampleRate > 0) {
    const ma_uint64 frames =
        (ma_uint64)self->device.playback.internalPeriodSizeInFrames *
        self->device.playback.internalPeriods;
    ma_atomic_store_32(&self->held,
                       (ma_uint32)(frames * MPX_SOUND_RATE /
                                   self->device.playback.internalSampleRate));
  }
  if (ma_device_start(&self->device) == MA_SUCCESS) return 1;
  close_device(self);
  return 0;
}

static int open_one(open_device* self, const char* id) {
  ma_device_id device;
  close_device(self);
  if (!ensure_context(self->layer)) return 0;
  ma_atomic_store_32(&self->opened, ma_atomic_load_32(&self->opened) + 1);
  if (self->kind == MPX_SOUND_INPUT) ma_pcm_rb_reset(&self->layer->recorded);
  if (id[0] != 0 && read_id(id, &device) && start_device(self, &device)) {
    return (int)self->opened;
  }
  return start_device(self, NULL) ? (int)self->opened : 0;
}

static int list_devices(mpx_sound_layer* layer) {
  ma_device_info* found[2] = {NULL, NULL};
  ma_uint32 count[2] = {0, 0};
  listed_device* listed[2] = {NULL, NULL};
  const int done =
      ensure_context(layer) &&
      ma_context_get_devices(&layer->context, &found[MPX_SOUND_OUTPUT],
                             &count[MPX_SOUND_OUTPUT], &found[MPX_SOUND_INPUT],
                             &count[MPX_SOUND_INPUT]) == MA_SUCCESS;
  for (int kind = 0; kind < 2; kind++) {
    if (!done || count[kind] == 0) {
      count[kind] = 0;
      continue;
    }
    listed[kind] = (listed_device*)calloc(count[kind], sizeof(listed_device));
    if (listed[kind] == NULL) count[kind] = 0;
    for (ma_uint32 i = 0; i < count[kind]; i++) {
      write_id(&found[kind][i].id, listed[kind][i].id);
      strncpy(listed[kind][i].name, found[kind][i].name,
              MPX_SOUND_NAME_SIZE - 1);
      listed[kind][i].is_default = found[kind][i].isDefault != 0;
    }
  }
  ma_mutex_lock(&layer->mutex);
  for (int kind = 0; kind < 2; kind++) {
    free(layer->listed[kind]);
    layer->listed[kind] = listed[kind];
    layer->listed_count[kind] = (int32_t)count[kind];
  }
  ma_mutex_unlock(&layer->mutex);
  return done;
}

// --- The layer's thread ---

static int run_job(mpx_sound_layer* layer, const job* next) {
  open_device* device = &layer->devices[next->kind];
  switch (next->type) {
    case JOB_OPEN:
      return open_one(device, next->id);
    case JOB_CLOSE:
      close_device(device);
      return 1;
    case JOB_LIST:
      return list_devices(layer);
    case JOB_LOSE:
      // Stopped behind the layer's back: the same notice as a real loss.
      return device->is_open && ma_device_stop(&device->device) == MA_SUCCESS;
    case JOB_STALL:
      ma_sleep((ma_uint32)next->milliseconds);
      return 1;
    case JOB_QUIT:
      break;
  }
  return 0;
}

static ma_thread_result MA_THREADCALL run_layer(void* data) {
  mpx_sound_layer* layer = (mpx_sound_layer*)data;
  for (;;) {
    ma_semaphore_wait(&layer->wake);
    ma_mutex_lock(&layer->mutex);
    job* next = layer->first;
    if (next != NULL) {
      layer->first = next->next;
      if (layer->first == NULL) layer->last = NULL;
    }
    ma_mutex_unlock(&layer->mutex);
    if (next == NULL) continue;
    if (next->type == JOB_QUIT) {
      free(next);
      break;
    }
    const int done = run_job(layer, next);
    report(layer, MPX_SOUND_EVENT_ANSWER, next->request, done);
    free(next);
  }
  close_device(&layer->devices[MPX_SOUND_OUTPUT]);
  close_device(&layer->devices[MPX_SOUND_INPUT]);
  if (layer->has_context) ma_context_uninit(&layer->context);
  return (ma_thread_result)0;
}

// `quits` puts the job before all others: they will not be answered.
static int64_t ask(mpx_sound_layer* layer, job* next, int quits) {
  if (next == NULL) return 0;
  ma_mutex_lock(&layer->mutex);
  const int64_t request = next->request = layer->next_request++;
  if (quits) {
    next->next = layer->first;
    layer->first = next;
    if (layer->last == NULL) layer->last = next;
  } else {
    if (layer->last != NULL) {
      layer->last->next = next;
    } else {
      layer->first = next;
    }
    layer->last = next;
  }
  ma_mutex_unlock(&layer->mutex);
  ma_semaphore_release(&layer->wake);
  return request;
}

static job* new_job(job_type type, int32_t kind) {
  if (kind != MPX_SOUND_OUTPUT && kind != MPX_SOUND_INPUT) return NULL;
  job* next = (job*)calloc(1, sizeof(job));
  if (next == NULL) return NULL;
  next->type = type;
  next->kind = kind;
  return next;
}

// --- The interface ---

int32_t mpx_sound_abi_version(void) { return MPX_SOUND_ABI_VERSION; }

mpx_sound_layer* mpx_sound_layer_create(int32_t backend, mpx_sound_post_fn post,
                                        int64_t port) {
  mpx_sound_layer* layer = (mpx_sound_layer*)calloc(1, sizeof(mpx_sound_layer));
  if (layer == NULL) return NULL;
  layer->backend = backend;
  layer->post = post;
  layer->port = port;
  layer->next_request = 1;
  layer->next_source = 1;
  for (int kind = 0; kind < 2; kind++) {
    layer->devices[kind].layer = layer;
    layer->devices[kind].kind = kind;
  }
  if (ma_mutex_init(&layer->mutex) != MA_SUCCESS) goto no_mutex;
  if (ma_semaphore_init(0, &layer->wake) != MA_SUCCESS) goto no_wake;
  if (ma_pcm_rb_init(ma_format_f32, 1, INPUT_FRAMES, NULL, NULL,
                     &layer->recorded) != MA_SUCCESS) {
    goto no_recorded;
  }
  if (ma_thread_create(&layer->thread, ma_thread_priority_normal, 0, run_layer,
                       layer, NULL) != MA_SUCCESS) {
    goto no_thread;
  }
  return layer;

no_thread:
  ma_pcm_rb_uninit(&layer->recorded);
no_recorded:
  ma_semaphore_uninit(&layer->wake);
no_wake:
  ma_mutex_uninit(&layer->mutex);
no_mutex:
  free(layer);
  return NULL;
}

void mpx_sound_layer_destroy(mpx_sound_layer* layer) {
  if (layer == NULL) return;
  job* quit;
  // Nothing else ends the thread, so this one job may not go missing.
  while ((quit = new_job(JOB_QUIT, 0)) == NULL) ma_yield();
  ask(layer, quit, 1);
  ma_thread_wait(&layer->thread);
  while (layer->first != NULL) {
    job* next = layer->first;
    layer->first = next->next;
    free(next);
  }
  for (int i = 0; i < MPX_SOUND_SOURCES; i++) free(layer->slots[i].samples);
  for (int kind = 0; kind < 2; kind++) free(layer->listed[kind]);
  ma_pcm_rb_uninit(&layer->recorded);
  ma_semaphore_uninit(&layer->wake);
  ma_mutex_uninit(&layer->mutex);
  free(layer);
}

int64_t mpx_sound_device_open(mpx_sound_layer* layer, int32_t kind,
                              const char* id) {
  job* next = new_job(JOB_OPEN, kind);
  if (next != NULL && id != NULL) {
    strncpy(next->id, id, MPX_SOUND_ID_SIZE - 1);
  }
  return ask(layer, next, 0);
}

int32_t mpx_sound_output_held(mpx_sound_layer* layer) {
  return (int32_t)ma_atomic_load_32(&layer->devices[MPX_SOUND_OUTPUT].held);
}

int64_t mpx_sound_device_close(mpx_sound_layer* layer, int32_t kind) {
  return ask(layer, new_job(JOB_CLOSE, kind), 0);
}

int64_t mpx_sound_devices_list(mpx_sound_layer* layer) {
  return ask(layer, new_job(JOB_LIST, 0), 0);
}

int64_t mpx_sound_device_lose(mpx_sound_layer* layer, int32_t kind) {
  return ask(layer, new_job(JOB_LOSE, kind), 0);
}

int64_t mpx_sound_layer_stall(mpx_sound_layer* layer, int32_t milliseconds) {
  job* next = new_job(JOB_STALL, 0);
  if (next != NULL) next->milliseconds = milliseconds;
  return ask(layer, next, 0);
}

int32_t mpx_sound_device_at(mpx_sound_layer* layer, int32_t kind, int32_t index,
                            char* id, char* name) {
  int32_t result = -1;
  if (kind != MPX_SOUND_OUTPUT && kind != MPX_SOUND_INPUT) return result;
  ma_mutex_lock(&layer->mutex);
  if (index >= 0 && index < layer->listed_count[kind]) {
    const listed_device* device = &layer->listed[kind][index];
    memcpy(id, device->id, MPX_SOUND_ID_SIZE);
    memcpy(name, device->name, MPX_SOUND_NAME_SIZE);
    result = device->is_default;
  }
  ma_mutex_unlock(&layer->mutex);
  return result;
}

static int64_t add_source(mpx_sound_layer* layer, mpx_sound_read_fn read,
                          void* user, float* samples, int64_t length,
                          int32_t channels, float gain) {
  ma_mutex_lock(&layer->mutex);
  const int64_t id = layer->next_source++;
  ma_mutex_unlock(&layer->mutex);
  for (int i = 0; i < MPX_SOUND_SOURCES; i++) {
    source_slot* slot = &layer->slots[i];
    if (ma_atomic_load_32(&slot->state) == SLOT_LIVE) continue;
    hold(slot);
    // Another thread may have been faster.
    if (ma_atomic_load_32(&slot->state) == SLOT_LIVE) {
      let_go(slot);
      continue;
    }
    free(slot->samples);
    ma_atomic_store_64(&slot->id, (ma_uint64)id);
    slot->read = read;
    slot->user = user;
    slot->samples = samples;
    slot->length = length;
    slot->position = 0;
    slot->channels = channels;
    slot->gain = slot->target = gain;
    slot->step = 0;
    slot->ramp = 0;
    slot->ends = 0;
    ma_atomic_store_64(&slot->change, NO_CHANGE);
    ma_atomic_store_32(&slot->state, SLOT_LIVE);
    let_go(slot);
    return id;
  }
  return 0;
}

int64_t mpx_sound_source_play(mpx_sound_layer* layer, const float* samples,
                              int64_t frames, int32_t channels, float gain) {
  if (frames < 0 || channels < 1 || channels > CHANNELS) return 0;
  const size_t size = (size_t)frames * (size_t)channels * sizeof(float);
  float* copy = (float*)malloc(size > 0 ? size : 1);
  if (copy == NULL) return 0;
  memcpy(copy, samples, size);
  const int64_t id =
      add_source(layer, NULL, NULL, copy, frames, channels, gain);
  if (id == 0) free(copy);
  return id;
}

int64_t mpx_sound_source_attach(mpx_sound_layer* layer, mpx_sound_read_fn read,
                                void* user, float gain) {
  if (read == NULL) return 0;
  return add_source(layer, read, user, NULL, 0, CHANNELS, gain);
}

static int plays(source_slot* slot, int64_t source) {
  return ma_atomic_load_32(&slot->state) == SLOT_LIVE &&
         (int64_t)ma_atomic_load_64(&slot->id) == source;
}

void mpx_sound_source_gain(mpx_sound_layer* layer, int64_t source, float gain,
                           int32_t frames, int32_t ends) {
  for (int i = 0; i < MPX_SOUND_SOURCES; i++) {
    source_slot* slot = &layer->slots[i];
    if (!plays(slot, source)) continue;
    ma_atomic_store_64(&slot->change, pack_change(gain, frames, ends));
    return;
  }
}

void mpx_sound_source_remove(mpx_sound_layer* layer, int64_t source) {
  for (int i = 0; i < MPX_SOUND_SOURCES; i++) {
    source_slot* slot = &layer->slots[i];
    if (!plays(slot, source)) continue;
    hold(slot);
    if (plays(slot, source)) {
      ma_atomic_store_32(&slot->state, SLOT_FREE);
      free(slot->samples);
      slot->samples = NULL;
    }
    let_go(slot);
    return;
  }
}

int32_t mpx_sound_input_read(mpx_sound_layer* layer, float* out,
                             int32_t frames) {
  int32_t got = 0;
  while (got < frames) {
    ma_uint32 count = (ma_uint32)(frames - got);
    void* from = NULL;
    if (ma_pcm_rb_acquire_read(&layer->recorded, &count, &from) != MA_SUCCESS ||
        count == 0) {
      break;
    }
    memcpy(out + got, from, count * sizeof(float));
    ma_pcm_rb_commit_read(&layer->recorded, count);
    got += (int32_t)count;
  }
  return got;
}

// --- Files ---

#define READ_FRAMES 4800

// Opens `file` for samples of the layer's kind, of two channels at the most.
static int open_decoder(const uint8_t* file, int64_t size, ma_uint32 seek_points,
                        ma_decoder* decoder) {
  if (file == NULL || size <= 0) return 0;
  ma_decoder_config config =
      ma_decoder_config_init(ma_format_f32, 0, MPX_SOUND_RATE);
  config.seekPointCount = seek_points;
  if (ma_decoder_init_memory(file, (size_t)size, &config, decoder) !=
      MA_SUCCESS) {
    return 0;
  }
  if (decoder->outputChannels <= CHANNELS) return 1;
  ma_decoder_uninit(decoder);
  config.channels = CHANNELS;
  return ma_decoder_init_memory(file, (size_t)size, &config, decoder) ==
         MA_SUCCESS;
}

int64_t mpx_sound_file_read(const uint8_t* file, int64_t size, int64_t longest,
                            float** samples, int32_t* channels) {
  ma_decoder decoder;
  if (longest <= 0 || !open_decoder(file, size, 0, &decoder)) return -1;
  const size_t frame = decoder.outputChannels * sizeof(float);
  float* data = NULL;
  int64_t room = 0;
  int64_t length = 0;
  // Read until it ends: the length a file states may be wrong.
  for (;;) {
    if (room - length < READ_FRAMES) {
      room = room * 2 + READ_FRAMES;
      if ((uint64_t)room > SIZE_MAX / frame) break;
      float* more = (float*)realloc(data, (size_t)room * frame);
      if (more == NULL) break;
      data = more;
    }
    ma_uint64 got = 0;
    ma_decoder_read_pcm_frames(&decoder,
                               data + length * decoder.outputChannels,
                               READ_FRAMES, &got);
    length += (int64_t)got;
    if (length > longest) break;
    if (got > 0) continue;
    if (length == 0) break;
    *channels = (int32_t)decoder.outputChannels;
    *samples = data;
    ma_decoder_uninit(&decoder);
    return length;
  }
  free(data);
  ma_decoder_uninit(&decoder);
  return -1;
}

void mpx_sound_samples_free(float* samples) { free(samples); }

// Points an MP3 is sought from: every few seconds of a song.
#define SEEK_POINTS 128

struct mpx_sound_file {
  ma_decoder decoder;
  int64_t position;
  int64_t length;
  uint8_t bytes[];
};

mpx_sound_file* mpx_sound_file_open(const uint8_t* file, int64_t size,
                                    int32_t* channels, int64_t* length) {
  if (file == NULL || size <= 0) return NULL;
  mpx_sound_file* self =
      (mpx_sound_file*)malloc(sizeof(mpx_sound_file) + (size_t)size);
  if (self == NULL) return NULL;
  memcpy(self->bytes, file, (size_t)size);
  if (!open_decoder(self->bytes, size, SEEK_POINTS, &self->decoder)) {
    free(self);
    return NULL;
  }
  ma_uint64 frames = 0;
  ma_decoder_get_length_in_pcm_frames(&self->decoder, &frames);
  self->position = 0;
  self->length = *length = (int64_t)frames;
  *channels = (int32_t)self->decoder.outputChannels;
  return self;
}

int64_t mpx_sound_file_next(void* file, float* samples, int64_t count) {
  mpx_sound_file* self = (mpx_sound_file*)file;
  const int64_t left = self->length - self->position;
  if (count > left) count = left;
  int64_t done = 0;
  while (done < count) {
    ma_uint64 got = 0;
    ma_decoder_read_pcm_frames(&self->decoder,
                               samples + done * self->decoder.outputChannels,
                               (ma_uint64)(count - done), &got);
    if (got == 0) break;
    done += (int64_t)got;
  }
  self->position += done;
  return done;
}

int32_t mpx_sound_file_seek(void* file, int64_t position) {
  mpx_sound_file* self = (mpx_sound_file*)file;
  // Nothing is read from the end on, wherever the decoder stands.
  if (position < self->length &&
      ma_decoder_seek_to_pcm_frame(&self->decoder, (ma_uint64)position) !=
          MA_SUCCESS) {
    return -1;
  }
  self->position = position;
  return 0;
}

void mpx_sound_file_close(void* file) {
  ma_decoder_uninit(&((mpx_sound_file*)file)->decoder);
  free(file);
}

void mpx_sound_layer_mix(mpx_sound_layer* layer, float* out, int32_t frames) {
  memset(out, 0, (size_t)frames * CHANNELS * sizeof(float));
  mix(layer, out, frames);
}
