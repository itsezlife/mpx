import 'dart:typed_data';

import 'package:mpx_core/src/audio/native_sound_file.dart';

/// A page has no native code.
bool get $hasPlainSoundFiles => false;

/// Always fails.
NativeSoundFile $openPlainSoundFile(Uint8List file) =>
    throw UnsupportedError('There is no native code on the web');
