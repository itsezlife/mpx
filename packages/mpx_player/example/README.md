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
# The same without a sound to be heard:
flutter test --dart-define=MUTED=true integration_test/player_engine_test.dart -d <device>
```

## Sound files alone

`integration_test/sound_alone_test.dart` plays an Ogg/Opus voice (Android only),
an MP3 and an M4A with no picture: the engine contract, each to its end, and on
Android the time from a play or a seek to the sound that leaves the device.
Muted; `shared_player_test.dart` has the same files in the two slots.

```shell
flutter test integration_test/sound_alone_test.dart -d <device>
# Heard, each file at 1, 1.2, 1.5 and 2:
flutter test --dart-define=BY_EAR=true --name "by ear" \
  integration_test/sound_alone_test.dart -d <device>
```

## The sound of a clip

`integration_test/clip_sounds_test.dart` holds `PlatformClipSounds` to its contract
on the device's own decoder, with tones at known times. Nothing is heard. On a
phone the run removes the example app and its data when it is done. A Mac needs no
build of the app: `flutter test test/clip` in the package.

```shell
flutter test integration_test/clip_sounds_test.dart -d <device>
```

## In a browser

```shell
# Ogg/Opus through the browser and through the codec, in headless Chrome:
CHROME_EXECUTABLE=$PWD/../tool/chrome.sh \
  flutter test --platform chrome test/web_test.dart
# Heard, with a button per file; open the printed address in any browser:
flutter run -d web-server -t integration_test/web_by_ear.dart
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

## The PCM path

`integration_test/pcm_path_test.dart` plays a voice file through the codec, the
stretch and the system's output on iOS and macOS, and measures it: the time to
the first and the last sound, seeks, a minute at each speed against the
output's clock, underruns under load, a lost device. The output runs muted. The
numbers are printed after `PCM`. A Mac needs no build of the app.

```shell
# Muted, on this Mac and on a simulator:
flutter test test/pcm_path_test.dart
flutter test integration_test/pcm_path_test.dart -d <simulator>
# Heard: the file at 1, 1.2, 1.5, 2 and 2.5. Without PCM_VOICE, a drawn sound.
flutter test --dart-define=PCM_BY_EAR=true \
  --dart-define=PCM_VOICE=<path of an .ogg> test/pcm_path_test.dart
flutter test --dart-define=PCM_BY_EAR=true \
  --dart-define=PCM_VOICE=<path of an .ogg> \
  integration_test/pcm_path_test.dart -d <simulator>
# Written as WAV files into a folder that is there:
flutter test --plain-name "written to files" \
  --dart-define=PCM_RENDER=<folder> --dart-define=PCM_VOICE=<path of an .ogg> \
  test/pcm_path_test.dart
```

## The engines of sound alone

`integration_test/sound_engines_test.dart` runs the engine contract over them and
plays, seeks, loops and changes the speed on the real output;
`integration_test/shared_player_test.dart` runs the shared player over all of
them. The bundled songs are 56 dB below full: nothing is heard.

```shell
flutter test integration_test/sound_engines_test.dart -d <device>
flutter test integration_test/shared_player_test.dart -d <device>
# Heard: an MP3, M4A or FLAC of over 40 s on the platform's own player. Not on
# macOS, where the app may not read the file.
flutter test --plain-name "by ear" --dart-define=SONG=<path of the song> \
  integration_test/sound_engines_test.dart -d <simulator>
```

`integration_test/streamed_sound_test.dart` plays an Ogg/Opus file that a local
server holds back in parts, muted: it waits at a hole, goes on, and is sought
into what is not there. Android has no PCM path: there this test runs nothing,
and `sound_engines_test.dart` the MP3, M4A and FLAC files alone.

## The system's media controls

`integration_test/now_playing_test.dart` holds `AppleNowPlayingSurface` to its
contract. A probe in this example alone reads what the system's info and command
centers hold and gives the command center a command as the system does, by a call
that is not public; no other app is told. Then a real song is moved the same way.
Nothing is heard. The lock screen, Control Center, media keys and a headset's
buttons are left to try by hand.

```shell
flutter test integration_test/now_playing_test.dart -d <simulator or macos>
# A song for a minute behind another app. When the log says so, open another one
# (xcrun simctl launch booted com.apple.Preferences). A simulator suspends no app,
# so there it says nothing of whether iOS lets the app live.
flutter test --dart-define=BACKGROUND=true --plain-name "out of sight" \
  integration_test/now_playing_test.dart -d <iOS device>
```

On an Android phone `integration_test/now_playing_android_test.dart` does the same
for `AndroidNowPlayingSurface`: a probe reads the app's own notification, session
and service and presses the entry's buttons.

```shell
# Installs the example and removes it, with its data, when it is done.
flutter test integration_test/now_playing_android_test.dart -d <phone>
# A song that may not play out of sight.
flutter test integration_test/background_android_test.dart -d <phone>
# The library, through the browser a car's screen uses.
flutter test integration_test/library_android_test.dart -d <phone>
(cd android && ./gradlew :mpx_player:testDebugUnitTest) # when the service goes
```

## Measuring the sound arbiter

`integration_test/sound_measurement_test.dart` measures, over a native probe
that is in this example alone, how long after a system event a player is silent
when the arbiter in Dart decides and when the platform's side pauses by itself;
the platform's own calls; the latency of a short sample. The output runs muted:
nothing is heard. Each number is taken in two runs, printed as tables after
`SOUND`; the screen says which step of the run it is.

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
