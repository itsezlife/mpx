// The PCM path: plays a file whose samples native code reads (an Ogg/Opus
// voice through a codec package) at any speed with its pitch kept.
//
// A player has a thread of its own that reads, stretches and keeps a fifth of
// a second ready; whoever makes the sound takes it from there, block by block,
// on its own thread. Every call may come from any thread and returns at once
// unless it says otherwise. Samples are 32-bit floats at MPX_PCM_RATE; a
// position counts samples of one channel of the file.

#ifndef MPX_PCM_H_
#define MPX_PCM_H_

#include <stdint.h>

#if defined(_WIN32)
#define MPX_PCM_EXPORT __declspec(dllexport)
#else
#define MPX_PCM_EXPORT __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

#define MPX_PCM_ABI_VERSION 5
#define MPX_PCM_RATE 48000

// What a file answers when it needs bytes that are not there yet, and bytes
// when they are not: the same call is made again later.
#define MPX_PCM_WAITS (-100)

typedef struct mpx_pcm_player mpx_pcm_player;

// An open file, as mpx_core's NativeSoundFile describes it.
typedef struct {
  void* user;
  int64_t (*read)(void* user, float* samples, int64_t count);
  int32_t (*seek)(void* user, int64_t position);
  void (*close)(void* user);
  int32_t channels;
  int64_t length;
} mpx_pcm_file;

// The bytes of a file on its way, as mpx_core's NativeSoundBytes describes
// them.
typedef struct {
  void* user;
  int64_t (*read)(void* user, int64_t offset, uint8_t* bytes, int64_t count);
  void (*close)(void* user);
  int64_t length;
} mpx_pcm_bytes;

// What a player reports: a message of one number, posted to a Dart port.
enum {
  // The last sample was handed over; it is still on its way out.
  MPX_PCM_EVENT_ENDED = 1,
  // The file cannot be read any further, or not be stretched for want of
  // memory. What was read is still heard.
  MPX_PCM_EVENT_UNREADABLE = 2,
  // There is no output, or it did not run in time. The player stands.
  MPX_PCM_EVENT_NO_OUTPUT = 3,
  // The output's device is gone. The player goes on in the system's default
  // one.
  MPX_PCM_EVENT_OUTPUT_LOST = 4,
  // Nothing is left to hear until more of the file is there; see
  // mpx_pcm_player_landed.
  MPX_PCM_EVENT_WAITS = 5,
  // It no longer waits.
  MPX_PCM_EVENT_GOES_ON = 6,
  // The last sample has left the player's own output. After an ENDED, unless a
  // seek or a play came between; whoever takes the sound with
  // mpx_pcm_player_read knows by itself.
  MPX_PCM_EVENT_HEARD = 7,
};

// Who takes a player's sound.
enum {
  // Whoever calls mpx_pcm_player_read.
  MPX_PCM_OUTPUT_NONE = 0,
  // The player's own output: the audio unit of the system. Apple's alone, as
  // the silent one: a player that wants one elsewhere is not created.
  MPX_PCM_OUTPUT_SYSTEM = 1,
  // One that takes the time of a real one and is heard by nobody; for tests.
  MPX_PCM_OUTPUT_SILENT = 2,
};

typedef struct {
  int32_t kind;
  // Everything runs as if it were heard, and silence goes out.
  int32_t is_muted;
  // How long, in milliseconds, a player waits for an output that does not run.
  int32_t limit;
  // How long the output runs on without a sound.
  int32_t closes_after;
  // How long, in milliseconds, a silent output has a sound on its way out, as a
  // wireless device does; for tests.
  int32_t latency;
  // A Mac's own name of the device, or null for the system's default one.
  const char* device;
} mpx_pcm_setup;

// Dart's `Dart_PostCObject`.
typedef int8_t (*mpx_pcm_post_fn)(int64_t port, void* message);

// How a player did, to measure it. Times are nanoseconds of mpx_pcm_now, 0
// where there is none yet.
typedef struct {
  // Blocks that wanted more than was ready while it played.
  int64_t underruns;
  // When the first sample after a play or a seek left the device, and the last
  // one.
  int64_t sound_at;
  int64_t silent_at;
  // The frames the output has taken, silent ones too, and when the last of
  // them leaves: the output's clock.
  int64_t output_frames;
  int64_t output_at;
  // How long the output's thread was in the player, and the processor's time
  // the player's own thread took.
  int64_t taking;
  int64_t making;
  // How long the last seek or change of speed took to be ready.
  int64_t ready_in;
  int32_t is_output_running;
} mpx_pcm_stats;

MPX_PCM_EXPORT int32_t mpx_pcm_abi_version(void);

// The clock of every time here.
MPX_PCM_EXPORT int64_t mpx_pcm_now(void);

// Creates a player that stands at the start of `file`, which is its own from
// now on, also when there is no memory or no thread and this gives null.
MPX_PCM_EXPORT mpx_pcm_player* mpx_pcm_player_create(const mpx_pcm_file* file,
                                                     const mpx_pcm_setup* setup,
                                                     mpx_pcm_post_fn post,
                                                     int64_t port);

// Falls silent, then frees the player and closes the file, on a thread of its
// own. Whoever takes the sound with mpx_pcm_player_read has stopped before. A
// player whose output hangs is freed when it no longer does.
MPX_PCM_EXPORT void mpx_pcm_player_destroy(mpx_pcm_player* player);

MPX_PCM_EXPORT void mpx_pcm_player_play(mpx_pcm_player* player);

// Stops the sound within 5 ms of what is taken next. Safe on any thread that
// must not wait, a system event's own among them.
MPX_PCM_EXPORT void mpx_pcm_player_pause(mpx_pcm_player* player);

// Pauses, and returns once the output stands: what has to be before an audio
// session is turned off. Waits no longer than the setup's limit.
MPX_PCM_EXPORT void mpx_pcm_player_release(mpx_pcm_player* player);

// Goes on in the device `device`, as in the setup.
MPX_PCM_EXPORT void mpx_pcm_player_device(mpx_pcm_player* player,
                                          const char* device);

// Goes on in a new output, once the system's sound service is back after it was
// lost: the old one is dead then and does not say so.
MPX_PCM_EXPORT void mpx_pcm_player_reopen(mpx_pcm_player* player);

// Whether it is to sound: not after a pause and not after the end.
MPX_PCM_EXPORT int32_t mpx_pcm_player_plays(const mpx_pcm_player* player);

// Whether its last sample was handed over and no seek came since: an end it
// reported is old otherwise.
MPX_PCM_EXPORT int32_t mpx_pcm_player_is_at_end(mpx_pcm_player* player);

// Goes to a sample of the file, held to it. What sounds falls while the sound
// from there rises. The last of many calls counts.
MPX_PCM_EXPORT void mpx_pcm_player_seek(mpx_pcm_player* player,
                                        int64_t position);

// Plays at `speed`, 0.25 to 4, with the pitch of the file, from the sample that
// is taken next.
MPX_PCM_EXPORT void mpx_pcm_player_speed(mpx_pcm_player* player, float speed);

// Goes evenly to `volume`, 0 to 8, over `frames` of what is taken; at least
// over a moment too short to be heard, so that nothing clicks.
MPX_PCM_EXPORT void mpx_pcm_player_volume(mpx_pcm_player* player, float volume,
                                          int32_t frames);

// The last `frames` that were taken, both channels in one, as the file has them:
// before the volume. Gives how many there are, 0 while it does not play. For a
// meter: it holds nobody up, and right after a seek some may be of before.
MPX_PCM_EXPORT int32_t mpx_pcm_player_recent(mpx_pcm_player* player, float* out,
                                             int32_t frames);

// More of the file is there: a player that waits for it tries again. It does
// not try by itself.
MPX_PCM_EXPORT void mpx_pcm_player_landed(mpx_pcm_player* player);

// The sample that is heard now; after a seek the one asked for.
MPX_PCM_EXPORT int64_t mpx_pcm_player_position(mpx_pcm_player* player);

MPX_PCM_EXPORT void mpx_pcm_player_stats(mpx_pcm_player* player,
                                         mpx_pcm_stats* stats);

// Writes the next `frames` stereo frames to `out`, silence where there is
// nothing to hear, and gives `frames`: a source for mpx_core's sound device
// layer. For one thread at a time; it does not wait or allocate.
MPX_PCM_EXPORT int32_t mpx_pcm_player_read(void* player, float* out,
                                           int32_t frames);

// Opens a tap of `player`: a number whoever pulls the sound is handed in place
// of the player, so that nothing hangs on who ends first. 0 when too many are
// open. It closes with the player.
MPX_PCM_EXPORT int64_t mpx_pcm_tap_open(mpx_pcm_player* player);

// mpx_pcm_player_read of the player whose tap the number `tap` is; negative,
// which ends a source of the device layer, once that player is gone.
MPX_PCM_EXPORT int32_t mpx_pcm_tap_read(void* tap, float* out, int32_t frames);

// Reads the resource `key`, `length` bytes long, of the bytes cache's native
// reader, whose function table is at `reader_api`. It never waits: what is read
// and is not there is asked for, and what comes next ahead of it. 0 when the
// resource is not published, or there is no memory.
MPX_PCM_EXPORT int32_t mpx_pcm_bytes_open(const void* reader_api,
                                          const char* key, int64_t length,
                                          mpx_pcm_bytes* bytes);

// The byte the last reading of the `user` of such bytes waited for, -1 when it
// did not. From any thread, until they are closed.
MPX_PCM_EXPORT int64_t mpx_pcm_bytes_missing(const void* user);

// Keeps the output from doing anything for `milliseconds`, as a device that
// hangs; for tests.
MPX_PCM_EXPORT void mpx_pcm_player_stall(mpx_pcm_player* player,
                                         int32_t milliseconds);

// Takes the output away, as if its device were unplugged; for tests.
MPX_PCM_EXPORT void mpx_pcm_player_lose(mpx_pcm_player* player);

// Has a silent output fall dead without a word, as the system's do when its
// sound service is lost; for tests.
MPX_PCM_EXPORT void mpx_pcm_player_break(mpx_pcm_player* player);

// Makes a file of a copy of `frames` drawn samples, each reading of which
// takes `reads_in` microseconds and which cannot be read from the sample
// `breaks_at` on; for tests. Of one that `arrives` nothing is there until
// mpx_pcm_file_land. 0 when there is no memory.
MPX_PCM_EXPORT int32_t mpx_pcm_file_draw(const float* samples, int64_t frames,
                                         int32_t channels, int32_t reads_in,
                                         int64_t breaks_at, int32_t arrives,
                                         mpx_pcm_file* file);

// The samples from `start` up to `end` of a drawn file are there from now on.
// For as long as nobody has closed it.
MPX_PCM_EXPORT void mpx_pcm_file_land(void* file, int64_t start, int64_t end);

// Makes a file of `bytes` that are nothing but its samples; for tests. 0 when
// there is no memory; they stay the caller's then.
MPX_PCM_EXPORT int32_t mpx_pcm_file_bare(const mpx_pcm_bytes* bytes,
                                         int32_t channels, mpx_pcm_file* file);

#ifdef __cplusplus
}
#endif

#endif  // MPX_PCM_H_
