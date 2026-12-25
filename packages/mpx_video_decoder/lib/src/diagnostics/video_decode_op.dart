import 'package:mpx_core/mpx_core.dart';

/// The video decoder's diagnostics operations, category `video`: whether
/// the engine runs here, and where a clip that never plays stopped.
///
/// | Op | Level | Fields | Ids |
/// | --- | --- | --- | --- |
/// | [started] | info | `workers` | none |
/// | [unavailable] | warning | `availability` (`missingLibrary`, `abiMismatch`) | none |
/// | [opened] | debug | `width`, `height`, `alpha` (the clip's), `frameWidth`, `frameHeight` (decoded at) | the key |
/// | [rejected] | warning | `reason` (the binding's), `fallback` (whether the kind's fallback decoder is tried next) | the key |
/// | [failed] | warning | `stage` (`thumbnail`, `open`, `firstFrame`, `upload`), `error` (its type) | the key |
/// | [animationNotEncoded] | warning | `code`, `frames` | none |
///
/// A cancelled decode or encoding reports nothing: nobody waits for it.
enum VideoDecodeOp implements DiagnosticOp {
  /// An engine's workers all loaded the native library.
  started,

  /// An engine could not start: its binding is not available here, so the
  /// host registers no video decoder and video keeps its placeholder.
  unavailable,

  /// A clip opened: the binding reads its container and has a decoder for
  /// its codec.
  opened,

  /// The binding refused a clip: a codec or a size this build does not
  /// decode (the pipeline then tries the kind's fallback decoder), or a
  /// file it cannot read.
  rejected,

  /// A decode that got past the binding's verdict failed anyway.
  failed,

  /// The package's encoder wrote no animation; the caller got the failure.
  /// One that does not fit its limit of bytes is an answer and not told.
  animationNotEncoded;

  @override
  String get category => 'video';
}
