/// The Ogg/Opus codec of mpx: `LibopusCodec` fills the core's `OggOpusCodec`
/// seam over libopus, the same on every platform it is built for.
///
/// A host constructs one in its composition root and hands it, as the seam's
/// type, to the recorder and the player it builds.
library;

export 'src/libopus_codec.dart';
export 'src/libopus_web_files.dart';
