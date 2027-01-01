/// The environment variables `cargo build` needs per target: the NDK linker
/// for Android, the deployment target for iOS.
///
/// Kept apart from the hook entry so it is tested as a pure function.
library;

import 'package:code_assets/code_assets.dart';

import 'android_ndk.dart';
import 'targets.dart';

/// The lowest API level the NDK wrappers offered when this was written; the
/// hook always passes the app's level, so this only covers a config without
/// one.
const _defaultAndroidApi = 21;

/// The flag that aligns every PT_LOAD segment to 16 KB, which Google Play
/// requires of 64-bit apps targeting Android 15 and later. Always on: a
/// library aligned to 16 KB also loads on a 4 KB device.
const _androidPageFlags = ['-C', 'link-arg=-Wl,-z,max-page-size=16384'];

/// The library's kernels for 32-bit ARM are NEON in every build, and Rust leaves
/// it out of that target. Every device Android still runs on has it.
const _armv7Flags = ['-C', 'target-feature=+neon'];

/// Room in the Mach-O load commands: the Flutter tool rewrites a bundled
/// dylib's install name to a path in the app's build folder with
/// install_name_tool, which fails when the new name does not fit (a long
/// checkout path is enough). Always on for macOS and iOS.
const _appleHeaderPadFlags = [
  '-C',
  'link-arg=-Wl,-headerpad_max_install_names',
];

/// The C runtime inside the library: an app does not have to ship the Visual
/// C++ one beside it.
const _windowsRuntimeFlags = ['-C', 'target-feature=+crt-static'];

/// The variables to add to the process environment for building [target] of
/// the crate in [crate].
///
/// The flags replace the ones of the environment (`RUSTFLAGS`), so that a
/// library depends on the target alone. [ndk] is required for Android and
/// ignored elsewhere.
Map<String, String> cargoBuildEnvironment({
  required TinyasrTarget target,
  required Uri crate,
  AndroidNdk? ndk,
}) {
  final flags = [
    ...switch (target.os) {
      OS.android => [
        ..._androidPageFlags,
        if (target.arch == Architecture.arm) ..._armv7Flags,
      ],
      OS.iOS || OS.macOS => _appleHeaderPadFlags,
      OS.windows => _windowsRuntimeFlags,
      _ => const <String>[],
    },
    // A panic's message names its source file: without the folders of the
    // machine that built it.
    '--remap-path-prefix=${_withoutSlash(crate.toFilePath())}=tinyasr',
  ].join(_flagSeparator);
  return {
    'CARGO_ENCODED_RUSTFLAGS': flags,
    ...switch (target.os) {
      OS.android => _ndkVariables(target, ndk),
      OS.iOS => {
        if (target.iosVersion case final version?)
          'IPHONEOS_DEPLOYMENT_TARGET': '$version.0',
      },
      _ => const <String, String>{},
    },
  };
}

Map<String, String> _ndkVariables(TinyasrTarget target, AndroidNdk? ndk) {
  final triple = target.rustTriple;
  if (ndk == null || triple == null) {
    throw ArgumentError.value(
      ndk,
      'ndk',
      'an Android build needs the NDK and a supported triple '
          '(triple: $triple)',
    );
  }
  return {
    cargoTargetVariable(triple, 'LINKER'): ndk.linker(
      target.ndkClangTriple ?? triple,
      target.androidApi ?? _defaultAndroidApi,
    ),
    cargoTargetVariable(triple, 'AR'): ndk.ar,
  };
}

String _withoutSlash(String path) => path.endsWith('/') || path.endsWith(r'\')
    ? path.substring(0, path.length - 1)
    : path;

/// Cargo's separator inside `CARGO_ENCODED_RUSTFLAGS`.
const _flagSeparator = '\x1f';
