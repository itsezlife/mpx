// The system media transport controls of Windows for one app: shows a state and
// posts what its user presses.
//
// An entry has a thread of its own with a window nobody sees, to which the
// system ties the controls. Every call may come from any thread and returns at
// once: the thread shows the last state it was given.

#ifndef MPX_NOW_PLAYING_H_
#define MPX_NOW_PLAYING_H_

#include <stdint.h>

#define MPX_NOW_PLAYING_EXPORT __declspec(dllexport)

#ifdef __cplusplus
extern "C" {
#endif

typedef struct mpx_now_playing mpx_now_playing;

// What is offered: bits of `controls`.
enum {
  MPX_NOW_PLAYING_PLAY_PAUSE = 1 << 0,
  MPX_NOW_PLAYING_STOP = 1 << 1,
  MPX_NOW_PLAYING_PREVIOUS = 1 << 2,
  MPX_NOW_PLAYING_NEXT = 1 << 3,
  MPX_NOW_PLAYING_SEEK = 1 << 4,
  MPX_NOW_PLAYING_REPEAT = 1 << 5,
  MPX_NOW_PLAYING_SHUFFLE = 1 << 6,
  MPX_NOW_PLAYING_SPEED = 1 << 7,
};

// What is kept awake: bits of `wakes`.
enum {
  MPX_NOW_PLAYING_WAKES_APP = 1 << 0,
  MPX_NOW_PLAYING_WAKES_SCREEN = 1 << 1,
};

// What a cover is.
enum {
  // The one of the state before.
  MPX_NOW_PLAYING_COVER_KEPT = 0,
  MPX_NOW_PLAYING_COVER_NONE = 1,
  // The encoded image `cover`.
  MPX_NOW_PLAYING_COVER_BYTES = 2,
  // The file at `cover_address`.
  MPX_NOW_PLAYING_COVER_FILE = 3,
  // What the system fetches from `cover_address`.
  MPX_NOW_PLAYING_COVER_URI = 4,
};

// Texts are UTF-16 and end with a 0. Times are microseconds.
typedef struct {
  const uint16_t* title;
  const uint16_t* performer;
  const uint16_t* album;
  const uint8_t* cover;
  const uint16_t* cover_address;
  int64_t cover_length;
  int64_t position;
  // 0 while nobody knows it.
  int64_t duration;
  double speed;
  int32_t cover_kind;
  int32_t is_shown;
  int32_t is_playing;
  int32_t controls;
  // 0 for nothing, 1 for the item, 2 for the queue.
  int32_t repeat;
  int32_t is_shuffled;
  int32_t wakes;
} mpx_now_playing_state;

// What is posted: a number whose lowest four bits are one of these and the rest
// its value.
enum {
  MPX_NOW_PLAYING_HEARD_PLAY = 0,
  MPX_NOW_PLAYING_HEARD_PAUSE = 1,
  MPX_NOW_PLAYING_HEARD_STOP = 2,
  MPX_NOW_PLAYING_HEARD_PREVIOUS = 3,
  MPX_NOW_PLAYING_HEARD_NEXT = 4,
  // Microseconds.
  MPX_NOW_PLAYING_HEARD_SEEK = 5,
  // As `repeat`.
  MPX_NOW_PLAYING_HEARD_REPEAT = 6,
  MPX_NOW_PLAYING_HEARD_SHUFFLE = 7,
  // Millionths.
  MPX_NOW_PLAYING_HEARD_SPEED = 8,
  MPX_NOW_PLAYING_HEARD_OPEN = 9,
};

// Dart's `Dart_PostCObject`.
typedef int8_t (*mpx_now_playing_post_fn)(int64_t port, void* message);

// Creates an entry that shows nothing, or gives null for want of a thread.
MPX_NOW_PLAYING_EXPORT mpx_now_playing* mpx_now_playing_open(
    mpx_now_playing_post_fn post, int64_t port);

// Shows `state`, of which nothing is kept.
MPX_NOW_PLAYING_EXPORT void mpx_now_playing_show(
    mpx_now_playing* entry, const mpx_now_playing_state* state);

// Takes the entry away, and everything it keeps awake, and frees it. Nothing is
// posted once this returns.
MPX_NOW_PLAYING_EXPORT void mpx_now_playing_close(void* entry);

#ifdef __cplusplus
}
#endif

#endif  // MPX_NOW_PLAYING_H_
