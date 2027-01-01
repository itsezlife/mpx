# mpx_speech_bench

Writes down a voice message of twelve minutes on a device, once alone and once
interrupted by live speech, and tells the speed, the memory before, during and
after, and the frames the interface kept meanwhile. No model is in the app.

Live speech has a bench of its own: how long after a word it is written, what
the sound costs the interface, and the memory over ten minutes of silence. It
takes about three minutes.

Put the models and the sound into one folder first, from `packages/tinyasr`:

```sh
dart tool/fetch_models.dart <folder>
cp test/files/two_sentences.s16 <folder>/
```

On a computer:

```sh
SPEECH_BENCH=<folder> flutter test bench/bench_test.dart --name bench
SPEECH_BENCH=<folder> flutter test bench/bench_test.dart --name live
```

On an Android phone; for live speech add `--dart-define=LIVE=true` to the build:

```sh
flutter build apk --profile --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-profile.apk
adb shell mkdir -p /sdcard/Android/data/dev.mpx.speech_bench/files/bench
adb push <folder>/. /sdcard/Android/data/dev.mpx.speech_bench/files/bench/
adb logcat -c
adb shell am start -n dev.mpx.speech_bench/.MainActivity
adb logcat -s flutter | grep BENCH    # until "end"
adb uninstall dev.mpx.speech_bench
```
