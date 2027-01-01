# tinyasr_bench

Measures a recogniser on a device: loading, a recording, live sound, a cancel,
short words, memory, and the frames the interface kept meanwhile. No model is in
the app.

On a computer, with the models in `<folder>`
(`dart tool/fetch_models.dart <folder>` in the package) and the package's
`test/files/*.s16` beside them:

```sh
dart run bin/bench.dart <folder>
```

On an Android phone:

```sh
flutter build apk --profile --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-profile.apk
adb push <folder>/. /sdcard/Android/data/dev.mpx.tinyasr_bench/files/bench/
adb logcat -c
adb shell am start -n dev.mpx.tinyasr_bench/.MainActivity
adb logcat -s flutter | grep BENCH    # until "end"
adb uninstall dev.mpx.tinyasr_bench
```
