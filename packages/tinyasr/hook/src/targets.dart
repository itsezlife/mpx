/// The build target the hook sees, as one small value: what the manifest
/// keys artifacts by and what cargo compiles for.
///
/// Kept apart from the hook entry so the mapping is tested without running a
/// build.
library;

import 'package:code_assets/code_assets.dart';

/// An operating system, a CPU architecture and, on iOS, a device or
/// simulator SDK.
final class TinyasrTarget {
  /// Creates the target; [sdk] is only meaningful for [OS.iOS].
  const TinyasrTarget(
    this.os,
    this.arch, {
    this.sdk,
    this.androidApi,
    this.iosVersion,
  });

  /// The target of a hook's code configuration.
  factory TinyasrTarget.of(CodeConfig config) => TinyasrTarget(
    config.targetOS,
    config.targetArchitecture,
    sdk: config.targetOS == OS.iOS ? config.iOS.targetSdk : null,
    androidApi: config.targetOS == OS.android
        ? config.android.targetNdkApi
        : null,
    iosVersion: config.targetOS == OS.iOS ? config.iOS.targetVersion : null,
  );

  /// Every target the manifest has a key for, in the order the keys are
  /// published. [key] is the one place that spells the vocabulary; this list
  /// only says which targets exist, so [fromKey] and [keys] cannot drift from
  /// it (a test checks each entry round-trips).
  static const _published = <TinyasrTarget>[
    TinyasrTarget(OS.macOS, Architecture.arm64),
    TinyasrTarget(OS.macOS, Architecture.x64),
    TinyasrTarget(OS.iOS, Architecture.arm64, sdk: IOSSdk.iPhoneOS),
    TinyasrTarget(OS.iOS, Architecture.arm64, sdk: IOSSdk.iPhoneSimulator),
    TinyasrTarget(OS.iOS, Architecture.x64, sdk: IOSSdk.iPhoneSimulator),
    TinyasrTarget(OS.android, Architecture.arm64),
    TinyasrTarget(OS.android, Architecture.arm),
    TinyasrTarget(OS.android, Architecture.x64),
    TinyasrTarget(OS.linux, Architecture.x64),
    TinyasrTarget(OS.linux, Architecture.arm64),
    TinyasrTarget(OS.windows, Architecture.x64),
  ];

  /// Every manifest key, in publication order.
  static List<String> get keys => [for (final t in _published) t.key!];

  /// The target a manifest [key] names, or null for an unknown key.
  static TinyasrTarget? fromKey(String key) {
    for (final target in _published) {
      if (target.key == key) return target;
    }
    return null;
  }

  /// The operating system.
  final OS os;

  /// The CPU architecture.
  final Architecture arch;

  /// The iOS SDK (device or simulator); null elsewhere.
  final IOSSdk? sdk;

  /// The Android API level the app targets; null elsewhere.
  final int? androidApi;

  /// The iOS deployment target (the major version, such as 13); null
  /// elsewhere.
  final int? iosVersion;

  /// The manifest key of this target, `<os>-<arch>[-simulator]`, or null when
  /// the manifest has no key for it (an unlisted combination).
  ///
  /// Spelled out instead of derived from the enums' names: the keys are a
  /// published vocabulary, and a rename in `code_assets` must not silently
  /// orphan every artifact.
  String? get key => switch ((os, arch, sdk)) {
    (OS.macOS, Architecture.arm64, _) => 'macos-arm64',
    (OS.macOS, Architecture.x64, _) => 'macos-x64',
    (OS.iOS, Architecture.arm64, IOSSdk.iPhoneOS) => 'ios-arm64',
    (OS.iOS, Architecture.arm64, IOSSdk.iPhoneSimulator) =>
      'ios-arm64-simulator',
    (OS.iOS, Architecture.x64, IOSSdk.iPhoneSimulator) => 'ios-x64-simulator',
    (OS.android, Architecture.arm64, _) => 'android-arm64',
    (OS.android, Architecture.arm, _) => 'android-arm',
    (OS.android, Architecture.x64, _) => 'android-x64',
    (OS.linux, Architecture.x64, _) => 'linux-x64',
    (OS.linux, Architecture.arm64, _) => 'linux-arm64',
    (OS.windows, Architecture.x64, _) => 'windows-x64',
    _ => null,
  };

  /// The Rust target triple, or null when the package ships no library for this
  /// target (an iOS target without an SDK, any combination with no [key]).
  String? get rustTriple => switch (key) {
    'macos-arm64' => 'aarch64-apple-darwin',
    'macos-x64' => 'x86_64-apple-darwin',
    'ios-arm64' => 'aarch64-apple-ios',
    'ios-arm64-simulator' => 'aarch64-apple-ios-sim',
    'ios-x64-simulator' => 'x86_64-apple-ios',
    'android-arm64' => 'aarch64-linux-android',
    'android-arm' => 'armv7-linux-androideabi',
    'android-x64' => 'x86_64-linux-android',
    'linux-x64' => 'x86_64-unknown-linux-gnu',
    'linux-arm64' => 'aarch64-unknown-linux-gnu',
    'windows-x64' => 'x86_64-pc-windows-msvc',
    _ => null,
  };

  /// The prefix of the NDK's clang wrappers for this Android target
  /// (`<prefix><api>-clang`): the rust triple, except armv7, which the NDK
  /// spells `armv7a-linux-androideabi`. Null off Android.
  String? get ndkClangTriple => switch (key) {
    'android-arm' => 'armv7a-linux-androideabi',
    final key? when key.startsWith('android-') => rustTriple,
    _ => null,
  };

  /// The file cargo writes for the crate's `cdylib`.
  String get libraryFileName => switch (os) {
    OS.macOS || OS.iOS => 'libtinyasr_ffi.dylib',
    OS.windows => 'tinyasr_ffi.dll',
    _ => 'libtinyasr_ffi.so',
  };

  /// Whether a build host running [hostOs] on [hostArch] can compile this
  /// target from source.
  ///
  /// Apple targets need the Apple SDK, so only a Mac. Android needs only
  /// the NDK, which ships for all three desktop hosts. Linux and Windows
  /// build natively.
  bool buildableOn({required OS hostOs, required Architecture hostArch}) {
    if (rustTriple == null) return false;
    return switch (os) {
      OS.macOS || OS.iOS => hostOs == OS.macOS,
      OS.android =>
        hostOs == OS.macOS || hostOs == OS.linux || hostOs == OS.windows,
      OS.linux => hostOs == OS.linux && hostArch == arch,
      OS.windows => hostOs == OS.windows,
      _ => false,
    };
  }

  @override
  String toString() => '$os/$arch${sdk == null ? '' : '/${sdk!.type}'}';
}

/// The per-triple cargo variable `CARGO_TARGET_<TRIPLE>_<name>` (for
/// example `LINKER`, `AR`): the triple upper-cased with `-` as `_`.
String cargoTargetVariable(String triple, String name) =>
    'CARGO_TARGET_${triple.toUpperCase().replaceAll('-', '_')}_$name';
