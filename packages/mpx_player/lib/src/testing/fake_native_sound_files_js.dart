import 'package:mpx_player/src/testing/fake_native_sound_files.dart';

/// Not on the web: there is no native path.
FakeNativeSoundFiles $createFakeNativeSoundFiles() =>
    throw UnsupportedError('no native path on the web');
