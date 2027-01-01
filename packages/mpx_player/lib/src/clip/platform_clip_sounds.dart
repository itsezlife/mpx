import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/clip/platform_clip_sounds_vm.dart'
    if (dart.library.js_interop) 'package:mpx_player/src/clip/platform_clip_sounds_js.dart'
    as environment_specific;

/// The [ClipSounds] of this device: the sound of an MP4 or of a sound file
/// through the system's own decoder.
///
/// | | Decoder | Read | Rate |
/// | --- | --- | --- | --- |
/// | Android, iOS, macOS, Windows | the system's | in pieces | the file's |
/// | Web | the browser's | whole | an MP4's own, else 48 kHz |
/// | Linux | none: [supports] is false | | |
///
/// A read gives a second of sound at most, so that a close never waits long for
/// the one before it. The first sample is the file's zero: a sound track that
/// begins later has silence before it, and what its encoder put before zero is
/// left out. A browser may leave that silence out too (Chrome does). More than
/// two channels come as the system's decoder gives them: all, or mixed into two.
///
/// Where a file is cut short, what is there is read; then it either ends or
/// fails with [ClipSoundFailed.unreadable], as the system sees it.
///
/// **The web holds the whole sound** from the open to the close, 4 bytes for
/// each sample of each channel: 11.5 MB for a minute of 48 kHz in one channel,
/// 230 MB for 20 minutes, twice that in two channels. The file itself is in
/// memory with it while it is opened. A host keeps long files from it.
///
/// It may be used from any isolate. A clip that has no file but only its bytes
/// is written to the system's temporary folder until the sound is closed, but
/// on the web.
abstract interface class PlatformClipSounds implements ClipSounds {
  /// Those of this device.
  factory PlatformClipSounds() => environment_specific.$platformClipSounds();
}
