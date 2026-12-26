import 'dart:typed_data';

import 'package:mpx_core/src/audio/native_sound_file.dart';
import 'package:mpx_core/src/audio/testing/native_sound_calls.dart';

/// Not on the web: there is no native code to call.
ArrivingSoundBytes $createArrivingSoundBytes(Uint8List file) =>
    throw UnsupportedError('no native code on the web');

/// Not on the web: there is no native code to call.
CalledSoundFile $callSoundFile(NativeSoundFile file) =>
    throw UnsupportedError('no native code on the web');
