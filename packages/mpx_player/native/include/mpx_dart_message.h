// What this package's native code sends to a Dart port.
#ifndef MPX_DART_MESSAGE_H_
#define MPX_DART_MESSAGE_H_

#include <stdint.h>

// `Dart_CObject` of Dart's dart_native_api.h, as far as it is used here. Its
// layout is part of Dart's stable native interface.
typedef struct {
  int32_t type;
  union {
    int64_t as_int64;
    // As large as the largest one there.
    void* room[5];
  } value;
} mpx_dart_message;

// `Dart_CObject_kInt64`.
#define MPX_DART_INT64 3

#endif  // MPX_DART_MESSAGE_H_
