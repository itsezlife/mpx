/// The optional animation encoder: whether the app asks for it, and where a
/// build of it is.
library;

import 'dart:io';

import 'package:code_assets/code_assets.dart';

/// The user define (`hooks.user_defines.mpx_video_decoder` in the app's
/// pubspec) that bundles the encoder when it is `true`. Without it an app
/// carries nothing of it.
const animationEncoderDefine = 'animation_encoder';

/// The command that builds the encoder for the recipe's [target].
String encoderCommandFor(String target) =>
    'TARGET=$target packages/mpx_video_decoder/native/encoder/build.sh';

/// Whether [value], the [animationEncoderDefine] of an app, asks for the
/// encoder. Anything but a yes or a no is a mistake worth stopping at: the
/// app would go without what it asked for.
bool wantsAnimationEncoder(Object? value) => switch (value) {
  null || false || 'false' => false,
  true || 'true' => true,
  _ => throw FormatException(
    'hooks: user_defines: mpx_video_decoder: $animationEncoderDefine must be '
    'true or false, found $value',
  ),
};

/// What the encoder's library is called on [os].
String encoderLibraryName(OS os) =>
    os == OS.android ? 'libmpx_animation.so' : 'libmpx_animation.dylib';

/// Where a build for [target] lies under [build], a directory laid out as the
/// recipe's `.build`.
File encoderLibrary(
  Directory build, {
  required String target,
  required OS os,
}) => File('${build.path}/$target/encoder/${encoderLibraryName(os)}');
