#!/bin/sh
# Makes a new Flutter app that depends on this package, builds it for a
# platform and looks for the library in what was built:
#
#   native/tool/clean_app.sh <android|ios|macos|linux|windows|web>
#
# For the promise that an app needs no Rust: run it where cargo is not found.
# With native/prebuilts.json for the sources here the library has to be in the
# app. Without it the build has to go through all the same, with a warning, and
# the app has to say that it has no library. On a desktop the app's own test
# asks it, so the library is loaded too.
set -eu

platform=$1
package=$PWD
if command -v cargo > /dev/null; then
  echo "cargo is on PATH: this would not show what a machine without it does"
  exit 64
fi
if [ -f native/prebuilts.json ] || [ "$platform" = web ]; then
  expected=library
else
  expected=nothing
fi

# In a folder of its own, out of the workspace.
app=$(mktemp -d)/clean_app
flutter create --platforms "$platform" --project-name clean_app "$app" \
  > /dev/null
cd "$app"
flutter pub add tinyasr --path "$package" > /dev/null
cat > lib/main.dart <<'DART'
import 'package:flutter/widgets.dart';
import 'package:tinyasr/tinyasr.dart';

void main() => runApp(
  Text('${TinyasrLibrary.availability}', textDirection: TextDirection.ltr),
);
DART
cat > test/widget_test.dart <<DART
import 'package:flutter_test/flutter_test.dart';
import 'package:tinyasr/tinyasr.dart';

void main() => test('the app knows whether it has the library', () {
  expect(
    TinyasrLibrary.availability,
    '$expected' == 'library'
        ? isA<TinyasrAvailable>()
        : isA<TinyasrUnavailable>(),
  );
});
DART

case $platform in
  macos | linux | windows) flutter test ;;
esac
# Newer versions of Xcode refuse the system versions of the app template.
case $platform in
  macos) sed -i.bak 's/\(MACOSX_DEPLOYMENT_TARGET\) = .*;/\1 = 12.0;/' macos/Runner.xcodeproj/project.pbxproj ;;
  ios) sed -i.bak 's/\(IPHONEOS_DEPLOYMENT_TARGET\) = .*;/\1 = 15.0;/' ios/Runner.xcodeproj/project.pbxproj ;;
esac
case $platform in
  android)
    flutter build apk --release
    built=build/app/outputs/flutter-apk
    ;;
  ios)
    flutter build ios --release --no-codesign
    built=build/ios/iphoneos
    ;;
  macos)
    flutter build macos --release
    built=build/macos/Build/Products/Release
    ;;
  *)
    flutter build "$platform" --release
    built=build/$platform
    ;;
esac

if [ "$platform" = android ]; then
  found=$(unzip -l "$built/app-release.apk" | grep tinyasr || true)
else
  found=$(find "$built" -name '*tinyasr*' ! -name '*.dSYM' ! -path '*/native_assets/*')
fi
echo "expected $expected, found:"
echo "$found"
case $platform in
  web) echo "$found" | grep -q 'tinyasr.wasm' ;;
  *)
    # The web's module is no asset of any other app.
    if echo "$found" | grep -q 'tinyasr.wasm'; then exit 1; fi
    if [ $expected = library ]; then
      echo "$found" | grep -q tinyasr_ffi
    else
      ! echo "$found" | grep -q tinyasr_ffi
    fi
    ;;
esac
