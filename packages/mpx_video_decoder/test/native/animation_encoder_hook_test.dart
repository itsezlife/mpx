import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:flutter_test/flutter_test.dart';

// The hook is not part of lib/: see hook_build_test.dart.
// ignore: avoid_relative_lib_imports, always_use_package_imports
import '../../hook/src/animation_encoder.dart';
// ignore: avoid_relative_lib_imports, always_use_package_imports
import '../../hook/src/video_prebuilts.dart';

void main() {
  test('an app has the encoder only when it says so', () {
    for (final no in [null, false, 'false']) {
      expect(wantsAnimationEncoder(no), isFalse, reason: '$no');
    }
    for (final yes in [true, 'true']) {
      expect(wantsAnimationEncoder(yes), isTrue, reason: '$yes');
    }
    expect(() => wantsAnimationEncoder('on'), throwsFormatException);
  });

  test('a build lies beside the decoder\'s for its target', () {
    expect(
      encoderLibrary(
        Directory('/b'),
        target: 'android-arm64',
        os: OS.android,
      ).path,
      '/b/android-arm64/encoder/libmpx_animation.so',
    );
    expect(
      encoderLibrary(Directory('/b'), target: 'ios-arm64', os: OS.iOS).path,
      '/b/ios-arm64/encoder/libmpx_animation.dylib',
    );
  });

  test('the encoder is matched to its sources apart from the decoder, whose '
      'published libraries stay valid', () {
    final native = Directory('native');
    final published = VideoPrebuiltManifest.parse(
      File('native/prebuilts.json').readAsStringSync(),
    );
    expect(videoSourceHash(native), published.sourceHash);
    expect(
      videoSourceHash(native, files: encoderSourceFiles),
      isNot(published.sourceHash),
    );
    expect(videoSourceFiles, isNot(contains('src/mpx_animation.c')));
  });
}
