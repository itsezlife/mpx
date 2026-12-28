import 'package:mpx_core/src/sound/device/sound_device_layer.dart';

/// A page has no devices of its own.
SoundDeviceLayer? $openSoundDeviceLayer({
  required bool isSilent,
  required Duration closesAfter,
  required Duration limit,
}) => null;
