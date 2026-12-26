# mpx_player example

Plays a bundled clip with sound on the platform player (AVPlayer on iOS and
macOS, Media3 on Android). The clip is served from a loopback origin and read
through `http_bytes_cache`'s native reader, as a host's CDN bytes would be.
The stream button switches to the same clip as an HLS stream (Android plays
it; Apple falls back to the MP4).

```shell
flutter run -d macos
# The PlayerEngine contract on the real backend:
flutter test integration_test -d macos
```

## The sound arbiter's hands

`integration_test/sound_hands_test.dart` holds `AppleSoundHands` to its
contract on the real channel and, on iOS, on the app's real audio session. The
events are made up, posted as the system posts them; nothing is heard. A video of the pool runs under them, too. It says
nothing of a call, another app's sound, a real headset, the earpiece's sensor
or the silent switch.

```shell
flutter test integration_test/sound_hands_test.dart -d <simulator or macos>
```

On an Android phone the same file holds `AndroidSoundHands` to the contract, on
the real audio focus: a second request of the app takes it away. A pulled
headset, Bluetooth and the sensor are left to try by hand. The run removes the
example app and its data from the phone when it is done.

```shell
flutter test integration_test/sound_hands_test.dart -d <phone>
```

## Measuring the sound arbiter

`integration_test/sound_measurement_test.dart` measures, over a native probe
that is in this example alone, how long after a system event a player is silent
when the arbiter in Dart decides and when the platform's side pauses by itself;
the platform's own calls; the latency of a short sample. The output runs muted:
nothing is heard. Each number is taken in two runs, printed as tables after
`SOUND`.

```shell
# Installs the example and removes it, with its data, when it is done.
flutter test integration_test/sound_measurement_test.dart -d <device>
# A profile build, which stays installed; end it with q after "All tests passed".
flutter run --profile -t integration_test/sound_measurement_test.dart -d <device>
# Real events made by hand; the log says when: interrupt the app, pull the
# headset out, and on Android go to the home screen.
flutter run --profile --dart-define=SOUND_BY_HAND=true \
  -t integration_test/sound_measurement_test.dart -d <device>
```
