#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#include "mpx_dart_message.h"
#include "mpx_pcm.h"
#include "mpx_pcm_threads.h"
#include "sonic.h"

// Only Apple's players have an output of their own; elsewhere all sound goes
// through one device layer that pulls it.
#if defined(__APPLE__)
#define HAS_OUTPUT 1
#include <dispatch/dispatch.h>

#include "mpx_pcm_output.h"
#else
#define HAS_OUTPUT 0
#endif

#define CHANNELS 2

// What is kept ready: long enough for a thread that is not served for a while,
// and one buffer of every device.
#define AHEAD (MPX_PCM_RATE / 5)
#define RING 16384
// Sound begins, and goes on after a lack, once this much is ready.
#define ENOUGH (MPX_PCM_RATE / 50)
// What is read of the file at a time, and the most `produce` gives.
#define STEP 960
// How long a rise and a fall take where the sound would click.
#define FADE (MPX_PCM_RATE / 200)
// What a change of speed makes before it takes over: enough, and what is heard
// of the old speed meanwhile.
#define MADE (ENOUGH * 4 + STEP)
#define NO_VOLUME UINT64_MAX
// The highest volume it takes: 18 dB over the file.
#define LOUDEST 8.0f
// How often the thread looks at a player that plays.
#define LOOK_NS (10 * 1000 * 1000)
#define MS_NS (1000 * 1000)
#define FRAME_NS (1e9 / MPX_PCM_RATE)
// A fall that is out before the output closes.
// A device takes up to 85 ms at once.
#define MOST_FALL_NS (100 * MS_NS)

// --- What is heard ---

// The sample of the file that leaves at a time, 0 where nobody knows when, and
// what comes before it: `speed` samples a frame, back to `floor`. Written by whoever holds the
// ring and read by anyone, without waiting for each other: a reader that finds
// `turn` odd or changed reads again.
typedef struct {
  _Atomic uint32_t turn;
  _Atomic double position;
  _Atomic double floor;
  _Atomic double speed;
  _Atomic int64_t at;
} heard_mark;

static void write_mark(heard_mark* mark, double position, double floor,
                       double speed, int64_t at) {
  atomic_fetch_add(&mark->turn, 1);
  atomic_store(&mark->position, position);
  atomic_store(&mark->floor, floor);
  atomic_store(&mark->speed, speed);
  atomic_store(&mark->at, at);
  atomic_fetch_add(&mark->turn, 1);
}

// --- The player ---

struct mpx_pcm_player {
  mpx_pcm_file file;
  mpx_pcm_post_fn post;
  int64_t port;

  pcm_mutex mutex;
  pcm_wake wake;
  mpx_pcm_setup setup;
#if HAS_OUTPUT
  // Every call of the output is made here: one may hang.
  dispatch_queue_t outputs;
  // On that queue alone.
  mpx_pcm_output* output;
  char* device;
#endif

  // Under the mutex.
  int32_t quits;
  int64_t output_asked_at;
  // Where a seek goes, -1 when none waits. Written under the mutex.
  _Atomic int64_t asked;
  // The speed to play at; it is played at `speed` once the ring was started
  // anew for it.
  _Atomic float asked_speed;

  // The player's thread alone.
  int32_t is_drained;
  // Where the file still has to go before it is read, -1 when it is there.
  int64_t seeks_to;
  // What `landings` was when the file was last tried, and whether the wait for
  // more of it is told.
  uint32_t tried_landings;
  int32_t told_wait;
  // The last sound was handed over and has not left the player's output yet.
  int32_t is_leaving;
  // Null at the speed of the file, whose samples are handed over as they are.
  sonicStream stretch;
  float block[STEP * CHANNELS];
  float made[MADE * CHANNELS];

  // Held to start the ring anew, and by whoever takes from it. The one that
  // takes only tries.
  atomic_flag busy;
  float ring[RING * CHANNELS];
  // Frames put into the ring and taken from it since it was started anew.
  _Atomic uint64_t written;
  _Atomic uint64_t taken;
  // Nothing comes after `written`.
  _Atomic int32_t is_over;
  // What comes after `written` is not there yet.
  _Atomic int32_t waits;
  // How often more of the file came. Written under the mutex.
  _Atomic uint32_t landings;
  // Whether what is ready is enough to go on.
  int32_t is_ready;
  // How far the sound has risen, up to FADE.
  int32_t rise;
  // What sounded when the ring was started anew, as loud as it was then.
  float tail[FADE * CHANNELS];
  int32_t tail_length;
  int32_t tail_taken;
  // The sample of the file the ring begins with.
  double base;
  // The sample it has sounded from without a break.
  double from;
  _Atomic float speed;
  float volume;
  float volume_to;
  float volume_step;
  int32_t volume_left;
  heard_mark heard;

  _Atomic int32_t plays;
  _Atomic int32_t has_ended;
  // Written under the mutex.
  _Atomic int32_t wants_output;
  _Atomic int32_t is_output_running;
  _Atomic int64_t read_at;

  _Atomic int64_t underruns;
  _Atomic int64_t sound_at;
  _Atomic int64_t silent_at;
  _Atomic int64_t output_frames;
  _Atomic int64_t output_at;
  _Atomic int64_t taking;
  _Atomic int64_t making;
  _Atomic int64_t ready_in;
  // A volume to go to: its bits, then the frames that takes. NO_VOLUME else.
  _Atomic uint64_t asked_volume;
};

int32_t mpx_pcm_abi_version(void) { return MPX_PCM_ABI_VERSION; }

int64_t mpx_pcm_now(void) { return pcm_now(); }

static void report(mpx_pcm_player* player, int64_t event) {
  mpx_dart_message message;
  message.type = MPX_DART_INT64;
  message.value.as_int64 = event;
  player->post(player->port, &message);
}

// The last sound was handed over. When it leaves, only an output says.
static void tell_end(mpx_pcm_player* player) {
  report(player, MPX_PCM_EVENT_ENDED);
  player->is_leaving = player->setup.kind != MPX_PCM_OUTPUT_NONE;
}

static void tell_heard(mpx_pcm_player* player) {
  if (!player->is_leaving) return;
  // Played again it comes to its end anew.
  if (atomic_load(&player->plays)) {
    player->is_leaving = 0;
  } else if (mpx_pcm_now() >= atomic_load(&player->silent_at)) {
    player->is_leaving = 0;
    report(player, MPX_PCM_EVENT_HEARD);
  }
}

// Whether the ring is about to be started anew.
static int is_asked(mpx_pcm_player* player) {
  return atomic_load(&player->asked) >= 0 ||
         atomic_load(&player->asked_speed) != atomic_load(&player->speed);
}

// The sample of the file that is taken next.
static double next_sample(mpx_pcm_player* player, uint64_t taken) {
  const double at = player->base + (double)taken * atomic_load(&player->speed);
  // A stretch may give a moment more than the file holds.
  return at < (double)player->file.length ? at : (double)player->file.length;
}

static void hold(mpx_pcm_player* player) {
  while (atomic_flag_test_and_set_explicit(&player->busy,
                                           memory_order_acquire)) {
    pcm_yield();
  }
}

static void let_go(mpx_pcm_player* player) {
  atomic_flag_clear_explicit(&player->busy, memory_order_release);
}

// --- Taking ---

static void apply_volume(mpx_pcm_player* player, float* out, int32_t frames,
                         int is_silent) {
  const uint64_t asked = atomic_exchange(&player->asked_volume, NO_VOLUME);
  if (asked != NO_VOLUME) {
    const uint32_t bits = (uint32_t)(asked >> 32);
    memcpy(&player->volume_to, &bits, sizeof(bits));
    player->volume_left = (int32_t)(asked & 0x7fffffff);
    player->volume_step =
        (player->volume_to - player->volume) / (float)player->volume_left;
    // With nothing to click, the shortest way is none.
    if (is_silent && player->volume_left <= FADE) {
      player->volume = player->volume_to;
      player->volume_left = 0;
    }
  }
  for (int32_t i = 0; i < frames; i++) {
    out[i * 2] *= player->volume;
    out[i * 2 + 1] *= player->volume;
    if (player->volume_left == 0) continue;
    player->volume += player->volume_step;
    if (--player->volume_left == 0) player->volume = player->volume_to;
  }
}

// Hands over the next frames; the first leaves at `leaves`, 0 where nobody
// knows.
static void take(mpx_pcm_player* player, float* out, int32_t frames,
                 int64_t leaves) {
  memset(out, 0, (size_t)frames * CHANNELS * sizeof(float));
  // It is being started anew: a block of silence hides in the fall and the
  // rise around that.
  if (atomic_flag_test_and_set_explicit(&player->busy, memory_order_acquire)) {
    return;
  }
  // Before `written`: one that no longer waits has written since.
  const int32_t waits = atomic_load(&player->waits);
  const uint64_t written =
      atomic_load_explicit(&player->written, memory_order_acquire);
  const int32_t is_over = atomic_load(&player->is_over);
  const int32_t plays = atomic_load(&player->plays);
  uint64_t taken = atomic_load(&player->taken);
  if (is_over || written - taken >= ENOUGH) player->is_ready = 1;
  const int is_silent =
      player->rise == 0 && player->tail_taken >= player->tail_length;
  int32_t first = -1;
  int32_t last = -1;
  for (int32_t i = 0; i < frames && player->tail_taken < player->tail_length;
       i++) {
    const int32_t at = player->tail_taken++;
    const float level = 1.0f - (float)at / FADE;
    out[i * 2] = player->tail[at * CHANNELS] * level;
    out[i * 2 + 1] = player->tail[at * CHANNELS + 1] * level;
  }
  for (int32_t i = 0; i < frames && player->is_ready; i++) {
    if (!plays && player->rise == 0) break;
    if (taken == written) {
      if (is_asked(player)) {
        // What comes next is on its way.
      } else if (is_over) {
        // In this order: the thread that reports it sleeps for good only once
        // it has seen neither.
        if (atomic_load(&player->plays)) {
          player->base = (double)player->file.length;
          atomic_store(&player->has_ended, 1);
          atomic_store(&player->plays, 0);
        }
      } else if (!waits) {
        atomic_fetch_add(&player->underruns, 1);
      }
      player->is_ready = 0;
      player->rise = 0;
      break;
    }
    if (player->rise == 0) player->from = next_sample(player, taken);
    // It falls towards what is missing, as before a pause.
    if (waits && written - taken < (uint64_t)player->rise) {
      player->rise = (int32_t)(written - taken);
    }
    if (first < 0) first = i;
    last = i;
    const float* from = &player->ring[(taken % RING) * CHANNELS];
    const float level = (float)player->rise / FADE;
    out[i * 2] += from[0] * level;
    out[i * 2 + 1] += from[1] * level;
    if (!plays) {
      player->rise--;
    } else if (player->rise < FADE) {
      player->rise++;
    }
    taken++;
  }
  apply_volume(player, out, frames, is_silent);
  atomic_store_explicit(&player->taken, taken, memory_order_release);
  if (first >= 0) {
    // What was handed over ends within the block where it falls silent.
    const int64_t end =
        leaves == 0 ? 0 : leaves + (int64_t)((last + 1) * FRAME_NS);
    write_mark(&player->heard, next_sample(player, taken), player->from,
               atomic_load(&player->speed), end);
    if (leaves != 0) {
      if (atomic_load(&player->sound_at) == 0) {
        atomic_store(&player->sound_at, leaves + (int64_t)(first * FRAME_NS));
      }
      atomic_store(&player->silent_at, end);
    }
  }
  let_go(player);
}

int32_t mpx_pcm_player_read(void* player, float* out, int32_t frames) {
  take((mpx_pcm_player*)player, out, frames, 0);
  return frames;
}

int64_t mpx_pcm_player_position(mpx_pcm_player* player) {
  const int64_t asked = atomic_load(&player->asked);
  if (asked >= 0) return asked;
  uint32_t turn;
  double position;
  double floor;
  double speed;
  int64_t at;
  do {
    turn = atomic_load(&player->heard.turn);
    position = atomic_load(&player->heard.position);
    floor = atomic_load(&player->heard.floor);
    speed = atomic_load(&player->heard.speed);
    at = atomic_load(&player->heard.at);
  } while (turn % 2 != 0 || turn != atomic_load(&player->heard.turn));
  const int64_t ahead = at - mpx_pcm_now();
  if (ahead > 0) position -= (double)ahead / FRAME_NS * speed;
  return (int64_t)(position > floor ? position : floor);
}

void mpx_pcm_player_stats(mpx_pcm_player* player, mpx_pcm_stats* stats) {
  stats->underruns = atomic_load(&player->underruns);
  stats->sound_at = atomic_load(&player->sound_at);
  stats->silent_at = atomic_load(&player->silent_at);
  stats->output_frames = atomic_load(&player->output_frames);
  stats->output_at = atomic_load(&player->output_at);
  stats->taking = atomic_load(&player->taking);
  stats->making = atomic_load(&player->making);
  stats->ready_in = atomic_load(&player->ready_in);
  stats->is_output_running = atomic_load(&player->is_output_running);
}

// --- Making ---

// The next samples of the file, into `block`: as the file's own reading, from
// where it was sent last.
static int64_t read_file(mpx_pcm_player* player) {
  if (player->seeks_to >= 0) {
    const int32_t status =
        player->file.seek(player->file.user, player->seeks_to);
    if (status == MPX_PCM_WAITS) return MPX_PCM_WAITS;
    player->seeks_to = -1;
    if (status < 0) report(player, MPX_PCM_EVENT_UNREADABLE);
  }
  return player->file.read(player->file.user, player->block, STEP);
}

// Puts the next samples of the file into the stretch. 0 when they are not there
// yet.
static int32_t feed(mpx_pcm_player* player) {
  const int64_t count = read_file(player);
  if (count == MPX_PCM_WAITS) return 0;
  const int is_taken =
      count > 0 ? sonicWriteFloatToStream(player->stretch, player->block,
                                          (int)count)
                : sonicFlushStream(player->stretch);
  player->is_drained = count <= 0 || !is_taken;
  if (count < 0 || !is_taken) report(player, MPX_PCM_EVENT_UNREADABLE);
  return 1;
}

// Writes the next frames to `out`, up to STEP. 0 when there are no more,
// MPX_PCM_WAITS when they are not there yet.
static int32_t produce(mpx_pcm_player* player, float* out) {
  int64_t count = 0;
  if (player->stretch != NULL) {
    while (sonicSamplesAvailable(player->stretch) == 0 && !player->is_drained) {
      if (!feed(player)) return MPX_PCM_WAITS;
    }
    count = sonicReadFloatFromStream(player->stretch, player->block, STEP);
  } else if (!player->is_drained) {
    count = read_file(player);
    if (count == MPX_PCM_WAITS) return MPX_PCM_WAITS;
    player->is_drained = count <= 0;
    if (count < 0) report(player, MPX_PCM_EVENT_UNREADABLE);
  }
  if (count <= 0) return 0;
  const int32_t channels = player->file.channels;
  for (int64_t i = 0; i < count; i++) {
    out[i * 2] = player->block[i * channels];
    out[i * 2 + 1] = player->block[i * channels + channels - 1];
  }
  return (int32_t)count;
}

// Whether nothing of the file came since it was last tried in vain.
static int is_waiting(mpx_pcm_player* player) {
  return atomic_load(&player->waits) &&
         atomic_load(&player->landings) == player->tried_landings;
}

static void fill(mpx_pcm_player* player) {
  float made[STEP * CHANNELS];
  if (is_waiting(player)) return;
  player->tried_landings = atomic_load(&player->landings);
  for (;;) {
    const uint64_t written = atomic_load(&player->written);
    const uint64_t taken =
        atomic_load_explicit(&player->taken, memory_order_acquire);
    if (written - taken >= AHEAD) return;
    const int32_t count = produce(player, made);
    if (count == 0) break;
    if (count == MPX_PCM_WAITS) {
      atomic_store(&player->waits, 1);
      return;
    }
    for (int32_t i = 0; i < count; i++) {
      memcpy(&player->ring[((written + (uint64_t)i) % RING) * CHANNELS],
             &made[i * CHANNELS], CHANNELS * sizeof(float));
    }
    atomic_store_explicit(&player->written, written + (uint64_t)count,
                          memory_order_release);
    atomic_store(&player->waits, 0);
  }
  atomic_store(&player->is_over, 1);
  atomic_store(&player->waits, 0);
}

// Tells when there is nothing left to hear for want of more of the file, and
// when there is again.
static void tell_wait(mpx_pcm_player* player) {
  const int32_t waits =
      atomic_load(&player->waits) &&
      atomic_load(&player->written) - atomic_load(&player->taken) < ENOUGH;
  if (waits == player->told_wait) return;
  player->told_wait = waits;
  report(player, waits ? MPX_PCM_EVENT_WAITS : MPX_PCM_EVENT_GOES_ON);
}

// Goes on at the sample `asked`, or where it is when that is negative. All that takes time is done while what sounds still
// does; only then is the ring started anew.
static void start_anew(mpx_pcm_player* player, int64_t asked) {
  const int64_t began = mpx_pcm_now();
  const float speed = atomic_load(&player->asked_speed);
  const float old_speed = atomic_load(&player->speed);
  const uint64_t taken_before = atomic_load(&player->taken);
  const int64_t position =
      asked >= 0 ? asked : (int64_t)next_sample(player, taken_before);
  player->seeks_to = position;
  player->tried_landings = atomic_load(&player->landings);
  player->is_drained = 0;
  if (player->stretch != NULL) sonicDestroyStream(player->stretch);
  player->stretch = NULL;
  if (speed != 1) {
    player->stretch = sonicCreateStream(MPX_PCM_RATE, player->file.channels);
    // Without memory for it the file's own speed is better than nothing.
    if (player->stretch != NULL) sonicSetSpeed(player->stretch, speed);
  }
  const int32_t wanted = asked >= 0 ? ENOUGH : MADE - STEP;
  int32_t made = 0;
  int32_t is_over = 0;
  int32_t waits = 0;
  while (made < wanted && !is_over) {
    const int32_t count = produce(player, &player->made[made * CHANNELS]);
    waits = count == MPX_PCM_WAITS;
    if (waits) break;
    is_over = count == 0;
    made += count;
  }

  hold(player);
  const uint64_t taken = atomic_load(&player->taken);
  const uint64_t left = atomic_load(&player->written) - taken;
  // The sound under way falls on; one that has not risen is not there.
  const float level = (float)player->rise / FADE;
  player->tail_taken = 0;
  player->tail_length = 0;
  while (level > 0 && player->tail_length < FADE &&
         (uint64_t)player->tail_length < left) {
    const int32_t i = player->tail_length++;
    const uint64_t at = (taken + (uint64_t)i) % RING;
    player->tail[i * 2] = player->ring[at * 2] * level;
    player->tail[i * 2 + 1] = player->ring[at * 2 + 1] * level;
  }
  memcpy(player->ring, player->made, (size_t)made * CHANNELS * sizeof(float));
  atomic_store(&player->written, (uint64_t)made);
  // What was heard at the old speed since is not heard again.
  uint64_t skipped = 0;
  if (asked < 0) {
    skipped = (uint64_t)((double)(taken - taken_before) * old_speed / speed);
    if (skipped > (uint64_t)made) skipped = (uint64_t)made;
  }
  atomic_store(&player->taken, skipped);
  atomic_store(&player->is_over, is_over);
  atomic_store(&player->waits, waits);
  // An end that is not told yet has stopped it all the same.
  const int32_t has_ended = atomic_exchange(&player->has_ended, 0);
  player->is_ready = 0;
  player->rise = 0;
  player->base = (double)position;
  atomic_store(&player->speed, speed);
  player->from = next_sample(player, skipped);
  write_mark(&player->heard, player->from, player->from, speed, 0);
  if (asked >= 0) atomic_store(&player->sound_at, 0);
  // Another seek may have come since; it is served next.
  if (asked >= 0) atomic_compare_exchange_strong(&player->asked, &asked, -1);
  let_go(player);
  if (has_ended) tell_end(player);
  if (asked >= 0) player->is_leaving = 0;
  atomic_store(&player->ready_in, mpx_pcm_now() - began);
}

// --- The output ---

#if HAS_OUTPUT

static void on_take(void* user, float* out, int32_t frames, int64_t leaves) {
  mpx_pcm_player* player = (mpx_pcm_player*)user;
  const int64_t began = mpx_pcm_now();
  take(player, out, frames, leaves);
  if (player->setup.is_muted) {
    memset(out, 0, (size_t)frames * CHANNELS * sizeof(float));
  }
  atomic_fetch_add(&player->output_frames, frames);
  atomic_store(&player->output_at, leaves + (int64_t)(frames * FRAME_NS));
  atomic_store(&player->read_at, began);
  atomic_fetch_add(&player->taking, mpx_pcm_now() - began);
}

static void settle_output(mpx_pcm_player* player);

static void close_output(mpx_pcm_player* player) {
  if (player->output != NULL) mpx_pcm_output_close(player->output);
  player->output = NULL;
  atomic_store(&player->is_output_running, 0);
}

static void on_lost(void* user, int64_t output) {
  mpx_pcm_player* player = (mpx_pcm_player*)user;
  dispatch_async(player->outputs, ^{
    // Another one may be open by now.
    if (player->output == NULL || mpx_pcm_output_id(player->output) != output) {
      return;
    }
    close_output(player);
    free(player->device);
    player->device = NULL;
    report(player, MPX_PCM_EVENT_OUTPUT_LOST);
    settle_output(player);
  });
}

// Stands for want of an output.
static void give_up(mpx_pcm_player* player) {
  pcm_mutex_lock(&player->mutex);
  atomic_store(&player->plays, 0);
  atomic_store(&player->wants_output, 0);
  pcm_mutex_unlock(&player->mutex);
  report(player, MPX_PCM_EVENT_NO_OUTPUT);
}

// Makes the output run or not, as it is wanted now. On its queue.
static void settle_output(mpx_pcm_player* player) {
  if (!atomic_load(&player->wants_output)) {
    if (player->output != NULL) mpx_pcm_output_stop(player->output);
    atomic_store(&player->is_output_running, 0);
    return;
  }
  if (player->output == NULL || !mpx_pcm_output_is_running(player->output)) {
    // Cut off when the output stopped, it rises again.
    hold(player);
    player->rise = 0;
    player->tail_length = 0;
    let_go(player);
  }
  const mpx_pcm_taker taker = {player, on_take, on_lost};
  for (;;) {
    const int is_old = player->output != NULL;
    if (!is_old) {
      player->output =
          mpx_pcm_output_open(player->setup.kind, player->device,
                              (int64_t)player->setup.latency * MS_NS, &taker);
    }
    if (player->output != NULL && mpx_pcm_output_start(player->output)) break;
    close_output(player);
    // One from before the system's sound service was lost never starts again.
    if (is_old) continue;
    if (player->device == NULL) {
      give_up(player);
      return;
    }
    // A device that is not there is replaced by the system's default one.
    free(player->device);
    player->device = NULL;
  }
  atomic_store(&player->is_output_running, 1);
}

// Under the mutex.
static void want_output(mpx_pcm_player* player, int32_t wants) {
  if (player->setup.kind == MPX_PCM_OUTPUT_NONE) return;
  atomic_store(&player->wants_output, wants);
  if (wants) player->output_asked_at = mpx_pcm_now();
  dispatch_async(player->outputs, ^{
    settle_output(player);
  });
}

// Tells an output that does not run, and closes one nobody needs. `idle_since`
// is when it was last played. Under the mutex; gives an event to report or 0.
static int64_t watch_output(mpx_pcm_player* player, int64_t* idle_since) {
  if (!atomic_load(&player->wants_output)) return 0;
  const int64_t now = mpx_pcm_now();
  if (atomic_load(&player->plays)) {
    *idle_since = now;
    const int64_t read_at = atomic_load(&player->read_at);
    const int64_t last = read_at > player->output_asked_at
                             ? read_at
                             : player->output_asked_at;
    if (now - last < (int64_t)player->setup.limit * MS_NS) return 0;
    atomic_store(&player->plays, 0);
    want_output(player, 0);
    return MPX_PCM_EVENT_NO_OUTPUT;
  }
  // What it was handed last may still be on its way out.
  const int64_t silent_at = atomic_load(&player->silent_at);
  const int64_t idle = now - (silent_at > *idle_since ? silent_at : *idle_since);
  if (idle >= (int64_t)player->setup.closes_after * MS_NS) {
    want_output(player, 0);
  }
  return 0;
}

// Returns once a player that was paused has fallen silent and that has left the
// device: what stops the output then cuts nothing.
static void wait_for_fall(mpx_pcm_player* player) {
  const int64_t until = mpx_pcm_now() + MOST_FALL_NS;
  while (atomic_load(&player->is_output_running) && mpx_pcm_now() < until) {
    hold(player);
    const int32_t is_silent = player->rise == 0;
    let_go(player);
    if (is_silent && mpx_pcm_now() >= atomic_load(&player->silent_at)) return;
    pcm_sleep(MS_NS);
  }
}

#else

static void want_output(mpx_pcm_player* player, int32_t wants) {
  (void)player;
  (void)wants;
}

static int64_t watch_output(mpx_pcm_player* player, int64_t* idle_since) {
  (void)player;
  (void)idle_since;
  return 0;
}

#endif

// --- The player's thread ---

static void finish(mpx_pcm_player* player) {
  if (player->stretch != NULL) sonicDestroyStream(player->stretch);
  player->file.close(player->file.user);
  pcm_wake_destroy(&player->wake);
  pcm_mutex_destroy(&player->mutex);
#if HAS_OUTPUT
  dispatch_release(player->outputs);
  free(player->device);
#endif
  free(player);
}

static PCM_THREAD_RESULT run(void* data) {
  mpx_pcm_player* player = (mpx_pcm_player*)data;
  pcm_thread_hurry();
  int64_t idle_since = 0;
  pcm_mutex_lock(&player->mutex);
  while (!player->quits) {
    const int64_t event = watch_output(player, &idle_since);
    pcm_mutex_unlock(&player->mutex);
    if (is_asked(player)) start_anew(player, atomic_load(&player->asked));
    fill(player);
    tell_wait(player);
    if (atomic_exchange(&player->has_ended, 0)) tell_end(player);
    tell_heard(player);
    if (event != 0) report(player, event);
    atomic_store(&player->making, pcm_thread_time());
    pcm_mutex_lock(&player->mutex);
    if (player->quits) break;
    if (is_asked(player)) continue;
    if (atomic_load(&player->waits) && !is_waiting(player)) continue;
    // Whoever takes the sound may not wake a thread, so it looks by itself.
    if (atomic_load(&player->plays) || atomic_load(&player->has_ended) ||
        atomic_load(&player->wants_output) || player->is_leaving) {
      pcm_wake_wait_for(&player->wake, &player->mutex, LOOK_NS);
    } else {
      pcm_wake_wait(&player->wake, &player->mutex);
    }
  }
  pcm_mutex_unlock(&player->mutex);
#if HAS_OUTPUT
  wait_for_fall(player);
  dispatch_async(player->outputs, ^{
    close_output(player);
    // Behind what the output has told until it closed.
    dispatch_async(player->outputs, ^{
      finish(player);
    });
  });
#else
  finish(player);
#endif
  return PCM_THREAD_DONE;
}

// --- Commands ---

mpx_pcm_player* mpx_pcm_player_create(const mpx_pcm_file* file,
                                      const mpx_pcm_setup* setup,
                                      mpx_pcm_post_fn post, int64_t port) {
  const int is_possible = HAS_OUTPUT || setup->kind == MPX_PCM_OUTPUT_NONE;
  mpx_pcm_player* player =
      is_possible ? (mpx_pcm_player*)calloc(1, sizeof(mpx_pcm_player)) : NULL;
  if (player == NULL) {
    file->close(file->user);
    return NULL;
  }
  player->file = *file;
  player->post = post;
  player->port = port;
  player->setup = *setup;
  player->setup.device = NULL;
#if HAS_OUTPUT
  player->device = setup->device != NULL ? strdup(setup->device) : NULL;
  player->outputs = dispatch_queue_create(
      "dev.mpx.pcm.output",
      dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,
                                              QOS_CLASS_USER_INITIATED, 0));
#endif
  atomic_flag_clear(&player->busy);
  atomic_store(&player->asked, -1);
  player->seeks_to = -1;
  atomic_store(&player->asked_speed, 1);
  atomic_store(&player->asked_volume, NO_VOLUME);
  player->volume = 1;
  atomic_store(&player->speed, 1);
  pcm_mutex_init(&player->mutex);
  pcm_wake_init(&player->wake);
  if (!pcm_thread_start(run, player)) {
    finish(player);
    return NULL;
  }
  return player;
}

static void close_taps(const mpx_pcm_player* player);

void mpx_pcm_player_destroy(mpx_pcm_player* player) {
  close_taps(player);
  atomic_store(&player->plays, 0);
  pcm_mutex_lock(&player->mutex);
  player->quits = 1;
  pcm_wake_signal(&player->wake);
  pcm_mutex_unlock(&player->mutex);
}

void mpx_pcm_player_play(mpx_pcm_player* player) {
  pcm_mutex_lock(&player->mutex);
  if (!atomic_exchange(&player->plays, 1)) atomic_store(&player->sound_at, 0);
  want_output(player, 1);
  pcm_wake_signal(&player->wake);
  pcm_mutex_unlock(&player->mutex);
}

void mpx_pcm_player_pause(mpx_pcm_player* player) {
  atomic_store(&player->plays, 0);
}

#if HAS_OUTPUT

void mpx_pcm_player_release(mpx_pcm_player* player) {
  if (player->setup.kind == MPX_PCM_OUTPUT_NONE) {
    mpx_pcm_player_pause(player);
    return;
  }
  const dispatch_semaphore_t stands = dispatch_semaphore_create(0);
  // The queue may come to it after this has given up.
  dispatch_retain(stands);
  atomic_store(&player->plays, 0);
  wait_for_fall(player);
  pcm_mutex_lock(&player->mutex);
  atomic_store(&player->plays, 0);
  want_output(player, 0);
  pcm_mutex_unlock(&player->mutex);
  dispatch_async(player->outputs, ^{
    dispatch_semaphore_signal(stands);
    dispatch_release(stands);
  });
  dispatch_semaphore_wait(
      stands,
      dispatch_time(DISPATCH_TIME_NOW, (int64_t)player->setup.limit * MS_NS));
  dispatch_release(stands);
}

void mpx_pcm_player_device(mpx_pcm_player* player, const char* device) {
  if (player->setup.kind == MPX_PCM_OUTPUT_NONE) return;
  char* copy = device != NULL ? strdup(device) : NULL;
  dispatch_async(player->outputs, ^{
    const int is_same = copy == NULL || player->device == NULL
                            ? copy == player->device
                            : strcmp(copy, player->device) == 0;
    free(player->device);
    player->device = copy;
    if (is_same) return;
    close_output(player);
    settle_output(player);
  });
}

void mpx_pcm_player_reopen(mpx_pcm_player* player) {
  if (player->setup.kind == MPX_PCM_OUTPUT_NONE) return;
  pcm_mutex_lock(&player->mutex);
  player->output_asked_at = mpx_pcm_now();
  pcm_mutex_unlock(&player->mutex);
  dispatch_async(player->outputs, ^{
    close_output(player);
    settle_output(player);
  });
}

void mpx_pcm_player_stall(mpx_pcm_player* player, int32_t milliseconds) {
  dispatch_async(player->outputs, ^{
    pcm_sleep((int64_t)milliseconds * MS_NS);
  });
}

void mpx_pcm_player_lose(mpx_pcm_player* player) {
  dispatch_async(player->outputs, ^{
    if (player->output == NULL) return;
    mpx_pcm_output_stop(player->output);
    on_lost(player, mpx_pcm_output_id(player->output));
  });
}

void mpx_pcm_player_break(mpx_pcm_player* player) {
  dispatch_async(player->outputs, ^{
    if (player->output != NULL) mpx_pcm_output_break(player->output);
  });
}

#else

void mpx_pcm_player_release(mpx_pcm_player* player) {
  mpx_pcm_player_pause(player);
}

void mpx_pcm_player_device(mpx_pcm_player* player, const char* device) {
  (void)player;
  (void)device;
}

void mpx_pcm_player_reopen(mpx_pcm_player* player) { (void)player; }

void mpx_pcm_player_stall(mpx_pcm_player* player, int32_t milliseconds) {
  (void)player;
  (void)milliseconds;
}

void mpx_pcm_player_lose(mpx_pcm_player* player) { (void)player; }

void mpx_pcm_player_break(mpx_pcm_player* player) { (void)player; }

#endif

void mpx_pcm_player_landed(mpx_pcm_player* player) {
  pcm_mutex_lock(&player->mutex);
  atomic_fetch_add(&player->landings, 1);
  pcm_wake_signal(&player->wake);
  pcm_mutex_unlock(&player->mutex);
}

int32_t mpx_pcm_player_plays(const mpx_pcm_player* player) {
  return atomic_load(&player->plays);
}

int32_t mpx_pcm_player_is_at_end(mpx_pcm_player* player) {
  hold(player);
  const int32_t is_at_end =
      !is_asked(player) && atomic_load(&player->is_over) &&
      atomic_load(&player->taken) == atomic_load(&player->written);
  let_go(player);
  return is_at_end;
}

void mpx_pcm_player_seek(mpx_pcm_player* player, int64_t position) {
  if (position > player->file.length) position = player->file.length;
  if (position < 0) position = 0;
  pcm_mutex_lock(&player->mutex);
  atomic_store(&player->asked, position);
  pcm_wake_signal(&player->wake);
  pcm_mutex_unlock(&player->mutex);
}

void mpx_pcm_player_speed(mpx_pcm_player* player, float speed) {
  if (speed > 4) speed = 4;
  // Also what is no number.
  if (!(speed >= 0.25f)) speed = 0.25f;
  pcm_mutex_lock(&player->mutex);
  atomic_store(&player->asked_speed, speed);
  pcm_wake_signal(&player->wake);
  pcm_mutex_unlock(&player->mutex);
}

void mpx_pcm_player_volume(mpx_pcm_player* player, float volume,
                           int32_t frames) {
  if (volume > LOUDEST) volume = LOUDEST;
  if (!(volume >= 0)) volume = 0;
  if (frames < FADE) frames = FADE;
  uint32_t bits;
  memcpy(&bits, &volume, sizeof(bits));
  atomic_store(&player->asked_volume, ((uint64_t)bits << 32) | (uint32_t)frames);
}

int32_t mpx_pcm_player_recent(mpx_pcm_player* player, float* out,
                              int32_t frames) {
  if (!atomic_load(&player->plays)) return 0;
  // What was taken stays until the player's thread comes round to it.
  const uint64_t most = RING - AHEAD - STEP;
  const uint64_t taken =
      atomic_load_explicit(&player->taken, memory_order_acquire);
  uint64_t count = frames > 0 ? (uint64_t)frames : 0;
  if (count > most) count = most;
  if (count > taken) count = taken;
  for (uint64_t i = 0; i < count; i++) {
    const float* from = &player->ring[((taken - count + i) % RING) * CHANNELS];
    out[i] = (from[0] + from[1]) / 2;
  }
  return (int32_t)count;
}

// --- Taps ---

// As many as the device layer has sources.
#define TAPS 64

// Held by whoever looks at the rest: a device's thread only tries.
typedef struct {
  atomic_flag busy;
  int64_t id;
  mpx_pcm_player* player;
} tap_slot;

// They outlive every player. A tap's number is that of its slot, and more with
// each time one is opened, so that an old one finds nobody.
static tap_slot taps[TAPS];
static _Atomic int64_t taps_opened;

static int try_tap(tap_slot* slot) {
  return !atomic_flag_test_and_set_explicit(&slot->busy, memory_order_acquire);
}

static void leave_tap(tap_slot* slot) {
  atomic_flag_clear_explicit(&slot->busy, memory_order_release);
}

int64_t mpx_pcm_tap_open(mpx_pcm_player* player) {
  for (int i = 0; i < TAPS; i++) {
    tap_slot* slot = &taps[i];
    while (!try_tap(slot)) pcm_yield();
    const int is_free = slot->player == NULL;
    if (is_free) {
      slot->player = player;
      slot->id = (atomic_fetch_add(&taps_opened, 1) + 1) * TAPS + i;
    }
    const int64_t id = slot->id;
    leave_tap(slot);
    if (is_free) return id;
  }
  return 0;
}

int32_t mpx_pcm_tap_read(void* tap, float* out, int32_t frames) {
  const int64_t id = (int64_t)(intptr_t)tap;
  if (id < TAPS) return -1;
  tap_slot* slot = &taps[id % TAPS];
  // It is being opened or closed: silence for a moment.
  if (!try_tap(slot)) return 0;
  int32_t count = -1;
  if (slot->id == id && slot->player != NULL) {
    take(slot->player, out, frames, 0);
    count = frames;
  }
  leave_tap(slot);
  return count;
}

// Returns once nobody takes from `player` through a tap any more.
static void close_taps(const mpx_pcm_player* player) {
  for (int i = 0; i < TAPS; i++) {
    tap_slot* slot = &taps[i];
    while (!try_tap(slot)) pcm_yield();
    if (slot->player == player) slot->player = NULL;
    leave_tap(slot);
  }
}

// --- Drawn files, for tests ---

typedef struct {
  float* samples;
  int64_t length;
  int64_t position;
  int32_t channels;
  int32_t reads_in;
  int64_t breaks_at;
  // Whether a sample is there; null where all are.
  _Atomic char* is_here;
} drawn_file;

static int64_t drawn_read(void* user, float* samples, int64_t count) {
  drawn_file* file = (drawn_file*)user;
  if (file->reads_in > 0) pcm_sleep((int64_t)file->reads_in * 1000);
  if (file->position >= file->breaks_at) return -1;
  const int64_t left = file->length - file->position;
  if (count > left) count = left;
  if (file->is_here != NULL && count > 0) {
    int64_t here = 0;
    while (here < count && atomic_load(&file->is_here[file->position + here])) {
      here++;
    }
    if (here == 0) return MPX_PCM_WAITS;
    count = here;
  }
  memcpy(samples, file->samples + file->position * file->channels,
         (size_t)(count * file->channels) * sizeof(float));
  file->position += count;
  return count;
}

static int32_t drawn_seek(void* user, int64_t position) {
  drawn_file* file = (drawn_file*)user;
  if (file->is_here != NULL && position < file->length &&
      !atomic_load(&file->is_here[position])) {
    return MPX_PCM_WAITS;
  }
  file->position = position;
  return 0;
}

static void drawn_close(void* user) {
  free(((drawn_file*)user)->samples);
  free((void*)((drawn_file*)user)->is_here);
  free(user);
}

int32_t mpx_pcm_file_draw(const float* samples, int64_t frames,
                          int32_t channels, int32_t reads_in,
                          int64_t breaks_at, int32_t arrives,
                          mpx_pcm_file* file) {
  const size_t size = (size_t)(frames * channels) * sizeof(float);
  drawn_file* drawn = (drawn_file*)calloc(1, sizeof(drawn_file));
  float* copy = (float*)malloc(size > 0 ? size : 1);
  if (drawn == NULL || copy == NULL) {
    free(drawn);
    free(copy);
    return 0;
  }
  memcpy(copy, samples, size);
  drawn->samples = copy;
  drawn->length = frames;
  drawn->channels = channels;
  drawn->reads_in = reads_in;
  drawn->breaks_at = breaks_at;
  if (arrives) {
    drawn->is_here = (_Atomic char*)calloc((size_t)frames + 1, 1);
    if (drawn->is_here == NULL) {
      drawn_close(drawn);
      return 0;
    }
  }
  *file = (mpx_pcm_file){drawn,       drawn_read, drawn_seek,
                         drawn_close, channels,   frames};
  return 1;
}

void mpx_pcm_file_land(void* file, int64_t start, int64_t end) {
  drawn_file* drawn = (drawn_file*)file;
  if (end > drawn->length) end = drawn->length;
  for (int64_t i = start; i < end; i++) atomic_store(&drawn->is_here[i], 1);
}
