import 'dart:math' as math;

import 'package:mpx_core/mpx_core.dart';

/// The library's numbers for what went wrong (`native/include/mpx_opus.h`), as
/// the seam's failures.
abstract final class OpusFailure {
  /// `MPX_OPUS_ERR_MEMORY`.
  static const int memory = -1;

  /// `MPX_OPUS_ERR_UNREADABLE`.
  static const int unreadable = -2;

  /// `MPX_OPUS_ERR_EMPTY`.
  static const int empty = -4;

  /// `MPX_OPUS_ERR_MISMATCHED`.
  static const int mismatched = -5;

  /// `MPX_OPUS_WAITS`, which is none.
  static const int waits = NativeSoundBytes.waits;

  /// The failure for the number [error].
  static OggOpusFailed of(int error) => OggOpusFailed(switch (error) {
    unreadable => OggOpusFailed.unreadable,
    empty => OggOpusFailed.emptyRange,
    mismatched => OggOpusFailed.mismatched,
    _ => OggOpusFailed.codec,
  }, cause: error);
}

/// The number that tells one stream from others.
abstract final class OpusSerial {
  static final math.Random _random = math.Random();

  /// Any 32 bits.
  // Not `1 << 32`, which is 0 on the web.
  static int next() => _random.nextInt(0x100000000);
}
