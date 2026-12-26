// The header documents the functions.
// ignore_for_file: public_member_api_docs

/// FFI bindings of the wrapper (`native/include/mpx_opus.h`).
///
/// `hook/build.dart` builds the code asset under this library's URI.
///
/// None is a leaf call: an encode or a decode of a long stretch must not hold
/// up the garbage collector of the other isolates.
@DefaultAsset('package:mpx_opus/src/binding/opus_symbols.dart')
library;

import 'dart:ffi';

/// The opaque `mpx_opus_encoder`.
final class OpusEncoderHandle extends Opaque {}

/// The opaque `mpx_opus_decoder`.
final class OpusDecoderHandle extends Opaque {}

/// The opaque `mpx_opus_editor`.
final class OpusEditorHandle extends Opaque {}

/// `mpx_opus_bytes`.
final class OpusBytesStruct extends Struct {
  external Pointer<Void> user;
  external Pointer<Void> read;
  external Pointer<Void> close;
  @Int64()
  external int length;
}

/// `MPX_OPUS_ABI_VERSION`: what these bindings are written for.
const int opusAbiVersion = 3;

@Native<Int32 Function()>(symbol: 'mpx_opus_abi_version')
external int opusLibraryAbiVersion();

@Native<
  Pointer<OpusEncoderHandle> Function(
    Int32,
    Int32,
    Int64,
    Uint32,
    Pointer<Int32>,
  )
>(symbol: 'mpx_opus_encoder_create')
external Pointer<OpusEncoderHandle> opusEncoderCreate(
  int bitrate,
  int forVoice,
  int pageSamples,
  int serial,
  Pointer<Int32> error,
);

@Native<Int32 Function(Pointer<OpusEncoderHandle>, Pointer<Float>, Int64)>(
  symbol: 'mpx_opus_encoder_add',
)
external int opusEncoderAdd(
  Pointer<OpusEncoderHandle> encoder,
  Pointer<Float> samples,
  int count,
);

@Native<Int32 Function(Pointer<OpusEncoderHandle>)>(
  symbol: 'mpx_opus_encoder_flush',
)
external int opusEncoderFlush(Pointer<OpusEncoderHandle> encoder);

@Native<Int32 Function(Pointer<OpusEncoderHandle>)>(
  symbol: 'mpx_opus_encoder_finish',
)
external int opusEncoderFinish(Pointer<OpusEncoderHandle> encoder);

@Native<Int64 Function(Pointer<OpusEncoderHandle>)>(
  symbol: 'mpx_opus_encoder_pending',
)
external int opusEncoderPending(Pointer<OpusEncoderHandle> encoder);

@Native<Void Function(Pointer<OpusEncoderHandle>, Pointer<Uint8>)>(
  symbol: 'mpx_opus_encoder_take',
)
external void opusEncoderTake(
  Pointer<OpusEncoderHandle> encoder,
  Pointer<Uint8> bytes,
);

@Native<Void Function(Pointer<Void>)>(symbol: 'mpx_opus_encoder_destroy')
external void opusEncoderDestroy(Pointer<Void> encoder);

@Native<
  Pointer<OpusDecoderHandle> Function(Pointer<Uint8>, Int64, Pointer<Int32>)
>(symbol: 'mpx_opus_decoder_open')
external Pointer<OpusDecoderHandle> opusDecoderOpen(
  Pointer<Uint8> bytes,
  int length,
  Pointer<Int32> error,
);

@Native<
  Pointer<OpusDecoderHandle> Function(Pointer<OpusBytesStruct>, Pointer<Int32>)
>(symbol: 'mpx_opus_decoder_open_bytes')
external Pointer<OpusDecoderHandle> opusDecoderOpenBytes(
  Pointer<OpusBytesStruct> bytes,
  Pointer<Int32> error,
);

@Native<Int32 Function(Pointer<OpusDecoderHandle>)>(
  symbol: 'mpx_opus_decoder_channels',
)
external int opusDecoderChannels(Pointer<OpusDecoderHandle> decoder);

@Native<Int64 Function(Pointer<OpusDecoderHandle>)>(
  symbol: 'mpx_opus_decoder_length',
)
external int opusDecoderLength(Pointer<OpusDecoderHandle> decoder);

@Native<Int64 Function(Pointer<OpusDecoderHandle>, Pointer<Float>, Int64)>(
  symbol: 'mpx_opus_decoder_read',
)
external int opusDecoderRead(
  Pointer<OpusDecoderHandle> decoder,
  Pointer<Float> samples,
  int count,
);

@Native<Int32 Function(Pointer<OpusDecoderHandle>, Int64)>(
  symbol: 'mpx_opus_decoder_seek',
)
external int opusDecoderSeek(Pointer<OpusDecoderHandle> decoder, int position);

@Native<Void Function(Pointer<Void>)>(symbol: 'mpx_opus_decoder_destroy')
external void opusDecoderDestroy(Pointer<Void> decoder);

@Native<Pointer<OpusEditorHandle> Function()>(symbol: 'mpx_opus_editor_create')
external Pointer<OpusEditorHandle> opusEditorCreate();

@Native<Int32 Function(Pointer<OpusEditorHandle>, Pointer<Uint8>, Int64)>(
  symbol: 'mpx_opus_editor_append',
)
external int opusEditorAppend(
  Pointer<OpusEditorHandle> editor,
  Pointer<Uint8> bytes,
  int length,
);

@Native<
  Int32 Function(Pointer<OpusEditorHandle>, Pointer<Uint8>, Int64, Int64, Int64)
>(symbol: 'mpx_opus_editor_append_range')
external int opusEditorAppendRange(
  Pointer<OpusEditorHandle> editor,
  Pointer<Uint8> bytes,
  int length,
  int start,
  int end,
);

@Native<Int32 Function(Pointer<OpusEditorHandle>, Uint32)>(
  symbol: 'mpx_opus_editor_finish',
)
external int opusEditorFinish(Pointer<OpusEditorHandle> editor, int serial);

@Native<Int64 Function(Pointer<OpusEditorHandle>)>(
  symbol: 'mpx_opus_editor_pending',
)
external int opusEditorPending(Pointer<OpusEditorHandle> editor);

@Native<Void Function(Pointer<OpusEditorHandle>, Pointer<Uint8>)>(
  symbol: 'mpx_opus_editor_take',
)
external void opusEditorTake(
  Pointer<OpusEditorHandle> editor,
  Pointer<Uint8> bytes,
);

@Native<Void Function(Pointer<OpusEditorHandle>)>(
  symbol: 'mpx_opus_editor_destroy',
)
external void opusEditorDestroy(Pointer<OpusEditorHandle> editor);
