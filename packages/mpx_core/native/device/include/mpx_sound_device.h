// The desktop's sound device layer: one output device that mixes every source
// of the app, one input device, and what happens to them.
//
// Nothing here waits for a device. Opening, closing and listing run on a
// thread of the layer, and their answers and everything else that happens
// come as events. Samples are 32-bit floats at MPX_SOUND_RATE.

#ifndef MPX_SOUND_DEVICE_H_
#define MPX_SOUND_DEVICE_H_

#include <stdint.h>

#if defined(_WIN32)
#define MPX_SOUND_EXPORT __declspec(dllexport)
#else
#define MPX_SOUND_EXPORT __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

#define MPX_SOUND_ABI_VERSION 4
#define MPX_SOUND_RATE 48000

// The most sources that sound at once.
#define MPX_SOUND_SOURCES 64

// Room for a device's id and name, the closing zero included.
#define MPX_SOUND_ID_SIZE 520
#define MPX_SOUND_NAME_SIZE 256

typedef struct mpx_sound_layer mpx_sound_layer;

// What a layer reports: a message of the three numbers {event, a, b}, posted
// to a Dart port from any thread. `a` and `b` are named at each event.
enum {
  // A request is done. a: the request; b: 0 where it failed, else 1, or for an
  // open the number of the opening.
  MPX_SOUND_EVENT_ANSWER = 1,
  // The output device stopped by itself: unplugged, or its service gone. a: the
  // number of its opening. The sources stay where they are and go on in the
  // next output opened.
  MPX_SOUND_EVENT_OUTPUT_LOST = 2,
  // The output follows the system's default device, which became another.
  MPX_SOUND_EVENT_OUTPUT_MOVED = 3,
  // The input device stopped by itself. a: the number of its opening.
  MPX_SOUND_EVENT_INPUT_LOST = 4,
  // A source is over. a: the source.
  MPX_SOUND_EVENT_SOURCE_ENDED = 5,
  // Recorded samples wait for mpx_sound_input_read.
  MPX_SOUND_EVENT_INPUT_READY = 6,
};
// Dart's `Dart_PostCObject`. Not a callback into Dart: a port that is closed,
// or whose isolate is gone, takes a message without harm.
typedef int8_t (*mpx_sound_post_fn)(int64_t port, void* message);

// Writes up to `frames` stereo frames to `out` and returns how many; the rest
// is silence. Negative ends the source. Called on the device's thread: it must
// not wait, allocate or call back into the layer.
typedef int32_t (*mpx_sound_read_fn)(void* user, float* out, int32_t frames);

// The systems a layer may work through.
enum {
  MPX_SOUND_BACKEND_SYSTEM = 0,
  // Devices that run in real time and are heard by nobody; for tests.
  MPX_SOUND_BACKEND_SILENT = 1,
};

enum { MPX_SOUND_OUTPUT = 0, MPX_SOUND_INPUT = 1 };

MPX_SOUND_EXPORT int32_t mpx_sound_abi_version(void);

// Null when there is no memory or no thread. Events go to `port` until
// mpx_sound_layer_destroy returns.
MPX_SOUND_EXPORT mpx_sound_layer* mpx_sound_layer_create(
    int32_t backend, mpx_sound_post_fn post, int64_t port);

// Closes everything. Waits for the layer's threads. No request still open is
// answered.
MPX_SOUND_EXPORT void mpx_sound_layer_destroy(mpx_sound_layer* layer);

// Each of the following asks the layer's thread and returns at once, with the
// request that MPX_SOUND_EVENT_ANSWER will name, or 0 when there is no memory.

// Opens device `id` for `kind`, or the system's default one for null and for a
// device that is not there. An open device of that kind is closed first.
MPX_SOUND_EXPORT int64_t mpx_sound_device_open(mpx_sound_layer* layer,
                                               int32_t kind, const char* id);
// The frames at MPX_SOUND_RATE the open output holds before they are heard, as
// far as its buffer says; 0 while none is open. From any thread.
MPX_SOUND_EXPORT int32_t mpx_sound_output_held(mpx_sound_layer* layer);
MPX_SOUND_EXPORT int64_t mpx_sound_device_close(mpx_sound_layer* layer,
                                                int32_t kind);
// Lists the devices for mpx_sound_device_at.
MPX_SOUND_EXPORT int64_t mpx_sound_devices_list(mpx_sound_layer* layer);
// Makes the open device of `kind` stop as if it were unplugged; for tests.
MPX_SOUND_EXPORT int64_t mpx_sound_device_lose(mpx_sound_layer* layer,
                                               int32_t kind);

// Keeps the layer's thread busy for `milliseconds`, as a device that hangs; for
// tests. It is answered then.
MPX_SOUND_EXPORT int64_t mpx_sound_layer_stall(mpx_sound_layer* layer,
                                               int32_t milliseconds);

// Device `index` of `kind` in the last list: writes its id and name and
// returns 1 for the system's default one, 0 for another, -1 past the end.
MPX_SOUND_EXPORT int32_t mpx_sound_device_at(mpx_sound_layer* layer,
                                             int32_t kind, int32_t index,
                                             char* id, char* name);

// Adds a source that plays a copy of `samples`, `channels` (1 or 2) values a
// frame. Returns its number, or 0 when there is no room.
MPX_SOUND_EXPORT int64_t mpx_sound_source_play(mpx_sound_layer* layer,
                                               const float* samples,
                                               int64_t frames,
                                               int32_t channels, float gain);

// Adds a source that `read` fills. Returns its number, or 0 when there is no
// room.
MPX_SOUND_EXPORT int64_t mpx_sound_source_attach(mpx_sound_layer* layer,
                                                 mpx_sound_read_fn read,
                                                 void* user, float gain);

// Takes a source to `gain` over `frames`; it then ends when `ends` is not 0.
MPX_SOUND_EXPORT void mpx_sound_source_gain(mpx_sound_layer* layer,
                                            int64_t source, float gain,
                                            int32_t frames, int32_t ends);

// Takes a source out, without an event. Its `read` is not running and is not
// called again once this returns.
MPX_SOUND_EXPORT void mpx_sound_source_remove(mpx_sound_layer* layer,
                                              int64_t source);

// Moves up to `frames` recorded frames, one value each, to `out` and returns
// how many.
MPX_SOUND_EXPORT int32_t mpx_sound_input_read(mpx_sound_layer* layer,
                                              float* out, int32_t frames);

// Mixes the next `frames` stereo frames into `out`, as the output device
// does. Only while no output is open; for tests.
MPX_SOUND_EXPORT void mpx_sound_layer_mix(mpx_sound_layer* layer, float* out,
                                          int32_t frames);

// Reads a whole WAV, MP3 or FLAC file, `size` bytes at `file`, into samples at
// MPX_SOUND_RATE with one channel, or two where it has more. Returns the
// frames, points `samples` at them, to be given to mpx_sound_samples_free, and
// sets `channels`. Negative, with nothing to free, when the file cannot be
// read, is longer than `longest` frames or when there is no memory. Needs no
// layer; called on any thread, which it keeps busy.
MPX_SOUND_EXPORT int64_t mpx_sound_file_read(const uint8_t* file, int64_t size,
                                             int64_t longest, float** samples,
                                             int32_t* channels);
MPX_SOUND_EXPORT void mpx_sound_samples_free(float* samples);

typedef struct mpx_sound_file mpx_sound_file;

// Opens a copy of such a file to be read bit by bit, at its start, as
// NativeSoundFile (lib/src/audio/native_sound_file.dart) describes: a `count`
// and a `position` count frames. Null when it cannot be read or there is no
// memory. Sets its `channels`, 1 or 2, and its `length`. Needs no layer.
MPX_SOUND_EXPORT mpx_sound_file* mpx_sound_file_open(const uint8_t* file,
                                                     int64_t size,
                                                     int32_t* channels,
                                                     int64_t* length);
MPX_SOUND_EXPORT int64_t mpx_sound_file_next(void* file, float* samples,
                                             int64_t count);
MPX_SOUND_EXPORT int32_t mpx_sound_file_seek(void* file, int64_t position);
MPX_SOUND_EXPORT void mpx_sound_file_close(void* file);

#ifdef __cplusplus
}
#endif

#endif  // MPX_SOUND_DEVICE_H_
