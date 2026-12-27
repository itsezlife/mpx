// The header documents the functions.
// ignore_for_file: public_member_api_docs

/// FFI bindings of the PCM path (`native/pcm/include/mpx_pcm.h`).
///
/// `hook/build.dart` builds the code asset under this library's URI.
@DefaultAsset('package:mpx_player/src/pcm/pcm_symbols.dart')
library;

import 'dart:ffi';

/// The opaque `mpx_pcm_player`.
final class PcmPlayerHandle extends Opaque {}

/// `mpx_pcm_file`.
final class PcmFileStruct extends Struct {
  external Pointer<Void> user;
  external Pointer<Void> read;
  external Pointer<Void> seek;
  external Pointer<Void> close;
  @Int32()
  external int channels;
  @Int64()
  external int length;
}

/// `mpx_pcm_bytes`.
final class PcmBytesStruct extends Struct {
  external Pointer<Void> user;
  external Pointer<Void> read;
  external Pointer<Void> close;
  @Int64()
  external int length;
}

@Native<Int64 Function(Pointer<PcmPlayerHandle>)>(symbol: 'mpx_pcm_tap_open')
external int pcmTapOpen(Pointer<PcmPlayerHandle> player);

@Native<Int32 Function(Pointer<Void>, Pointer<Float>, Int32)>(
  symbol: 'mpx_pcm_tap_read',
)
external int pcmTapRead(Pointer<Void> tap, Pointer<Float> out, int frames);

/// `mpx_pcm_stats`.
final class PcmStatsStruct extends Struct {
  @Int64()
  external int underruns;
  @Int64()
  external int soundAt;
  @Int64()
  external int silentAt;
  @Int64()
  external int outputFrames;
  @Int64()
  external int outputAt;
  @Int64()
  external int taking;
  @Int64()
  external int making;
  @Int64()
  external int readyIn;
  @Int32()
  external int isOutputRunning;
}

/// `mpx_pcm_setup`.
final class PcmSetupStruct extends Struct {
  @Int32()
  external int kind;
  @Int32()
  external int isMuted;
  @Int32()
  external int limit;
  @Int32()
  external int closesAfter;
  @Int32()
  external int latency;
  external Pointer<Char> device;
}

/// `MPX_PCM_OUTPUT_*`.
abstract final class PcmOutputNumber {
  static const int none = 0;
  static const int system = 1;
  static const int silent = 2;
}

/// `mpx_pcm_post_fn`: the type of `NativeApi.postCObject`.
typedef PcmPostNative = Int8 Function(Int64, Pointer<Dart_CObject>);

/// `MPX_PCM_ABI_VERSION`: what these bindings are written for.
const int pcmAbiVersion = 5;

/// `MPX_PCM_EVENT_*`.
abstract final class PcmEventNumber {
  static const int ended = 1;
  static const int unreadable = 2;
  static const int noOutput = 3;
  static const int outputLost = 4;
  static const int waits = 5;
  static const int goesOn = 6;
  static const int heard = 7;
}

@Native<Int32 Function()>(symbol: 'mpx_pcm_abi_version')
external int pcmLibraryAbiVersion();

@Native<Int64 Function()>(symbol: 'mpx_pcm_now', isLeaf: true)
external int pcmNow();

@Native<
  Pointer<PcmPlayerHandle> Function(
    Pointer<PcmFileStruct>,
    Pointer<PcmSetupStruct>,
    Pointer<NativeFunction<PcmPostNative>>,
    Int64,
  )
>(symbol: 'mpx_pcm_player_create')
external Pointer<PcmPlayerHandle> pcmPlayerCreate(
  Pointer<PcmFileStruct> file,
  Pointer<PcmSetupStruct> setup,
  Pointer<NativeFunction<PcmPostNative>> post,
  int port,
);

@Native<Void Function(Pointer<Void>)>(symbol: 'mpx_pcm_player_destroy')
external void pcmPlayerDestroy(Pointer<Void> player);

@Native<Void Function(Pointer<PcmPlayerHandle>)>(symbol: 'mpx_pcm_player_play')
external void pcmPlayerPlay(Pointer<PcmPlayerHandle> player);

@Native<Void Function(Pointer<PcmPlayerHandle>)>(symbol: 'mpx_pcm_player_pause')
external void pcmPlayerPause(Pointer<PcmPlayerHandle> player);

@Native<Void Function(Pointer<PcmPlayerHandle>, Int64)>(
  symbol: 'mpx_pcm_player_seek',
)
external void pcmPlayerSeek(Pointer<PcmPlayerHandle> player, int position);

@Native<Void Function(Pointer<PcmPlayerHandle>, Float)>(
  symbol: 'mpx_pcm_player_speed',
)
external void pcmPlayerSpeed(Pointer<PcmPlayerHandle> player, double speed);

@Native<Int32 Function(Pointer<PcmPlayerHandle>, Pointer<Float>, Int32)>(
  symbol: 'mpx_pcm_player_recent',
)
external int pcmPlayerRecent(
  Pointer<PcmPlayerHandle> player,
  Pointer<Float> out,
  int frames,
);

@Native<Void Function(Pointer<PcmPlayerHandle>, Float, Int32)>(
  symbol: 'mpx_pcm_player_volume',
)
external void pcmPlayerVolume(
  Pointer<PcmPlayerHandle> player,
  double volume,
  int frames,
);

@Native<Void Function(Pointer<PcmPlayerHandle>)>(
  symbol: 'mpx_pcm_player_release',
)
external void pcmPlayerRelease(Pointer<PcmPlayerHandle> player);

@Native<Void Function(Pointer<PcmPlayerHandle>, Pointer<Char>)>(
  symbol: 'mpx_pcm_player_device',
)
external void pcmPlayerDevice(
  Pointer<PcmPlayerHandle> player,
  Pointer<Char> device,
);

@Native<Void Function(Pointer<PcmPlayerHandle>, Int32)>(
  symbol: 'mpx_pcm_player_stall',
)
external void pcmPlayerStall(Pointer<PcmPlayerHandle> player, int milliseconds);

@Native<Void Function(Pointer<PcmPlayerHandle>)>(symbol: 'mpx_pcm_player_lose')
external void pcmPlayerLose(Pointer<PcmPlayerHandle> player);

@Native<Void Function(Pointer<PcmPlayerHandle>)>(
  symbol: 'mpx_pcm_player_reopen',
)
external void pcmPlayerReopen(Pointer<PcmPlayerHandle> player);

@Native<Void Function(Pointer<PcmPlayerHandle>)>(symbol: 'mpx_pcm_player_break')
external void pcmPlayerBreak(Pointer<PcmPlayerHandle> player);

@Native<Int32 Function(Pointer<PcmPlayerHandle>)>(
  symbol: 'mpx_pcm_player_plays',
)
external int pcmPlayerPlays(Pointer<PcmPlayerHandle> player);

@Native<Int32 Function(Pointer<PcmPlayerHandle>)>(
  symbol: 'mpx_pcm_player_is_at_end',
)
external int pcmPlayerIsAtEnd(Pointer<PcmPlayerHandle> player);

@Native<Int64 Function(Pointer<PcmPlayerHandle>)>(
  symbol: 'mpx_pcm_player_position',
)
external int pcmPlayerPosition(Pointer<PcmPlayerHandle> player);

@Native<Void Function(Pointer<PcmPlayerHandle>, Pointer<PcmStatsStruct>)>(
  symbol: 'mpx_pcm_player_stats',
)
external void pcmPlayerStats(
  Pointer<PcmPlayerHandle> player,
  Pointer<PcmStatsStruct> stats,
);

@Native<Int32 Function(Pointer<Void>, Pointer<Float>, Int32)>(
  symbol: 'mpx_pcm_player_read',
)
external int pcmPlayerRead(
  Pointer<Void> player,
  Pointer<Float> out,
  int frames,
);

@Native<
  Int32 Function(
    Pointer<Float>,
    Int64,
    Int32,
    Int32,
    Int64,
    Int32,
    Pointer<PcmFileStruct>,
  )
>(symbol: 'mpx_pcm_file_draw')
external int pcmFileDraw(
  Pointer<Float> samples,
  int frames,
  int channels,
  int readsIn,
  int breaksAt,
  int arrives,
  Pointer<PcmFileStruct> file,
);

@Native<
  Int32 Function(Pointer<Void>, Pointer<Char>, Int64, Pointer<PcmBytesStruct>)
>(symbol: 'mpx_pcm_bytes_open')
external int pcmBytesOpen(
  Pointer<Void> readerApi,
  Pointer<Char> key,
  int length,
  Pointer<PcmBytesStruct> bytes,
);

@Native<Int64 Function(Pointer<Void>)>(symbol: 'mpx_pcm_bytes_missing')
external int pcmBytesMissing(Pointer<Void> user);

@Native<Int32 Function(Pointer<PcmBytesStruct>, Int32, Pointer<PcmFileStruct>)>(
  symbol: 'mpx_pcm_file_bare',
)
external int pcmFileBare(
  Pointer<PcmBytesStruct> bytes,
  int channels,
  Pointer<PcmFileStruct> file,
);

@Native<Void Function(Pointer<Void>, Int64, Int64)>(symbol: 'mpx_pcm_file_land')
external void pcmFileLand(Pointer<Void> file, int start, int end);

@Native<Void Function(Pointer<PcmPlayerHandle>)>(
  symbol: 'mpx_pcm_player_landed',
)
external void pcmPlayerLanded(Pointer<PcmPlayerHandle> player);
