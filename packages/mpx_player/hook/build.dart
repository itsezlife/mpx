/// Builds the PCM path (`native/pcm`) into the code asset that
/// `lib/src/pcm/pcm_symbols.dart` binds to, and for Windows the system's media
/// controls (`native/now_playing/windows`) into the one of
/// `lib/src/now_playing/windows/windows_controls_symbols.dart`.
///
/// The path is for iOS, macOS, Windows and Linux, from C sources with the
/// target's own compiler: Android's own player opens everything.
///
/// The sound of a clip (`native/clip_sound`) goes into the one of
/// `lib/src/clip/clip_sound_symbols.dart`, for every system with a decoder of its
/// own: all but Linux.
library;

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final os = input.config.code.targetOS;
    final isApple = os == OS.iOS || os == OS.macOS;
    await _buildClipSound(input, output);
    if (!isApple && os != OS.windows && os != OS.linux) return;

    final map = input.packageRoot.resolve('native/pcm/mpx_pcm.map');
    output.dependencies.add(map);
    await CBuilder.library(
      name: 'mpx_pcm',
      assetName: 'src/pcm/pcm_symbols.dart',
      sources: [
        'native/pcm/src/mpx_pcm_bytes.c',
        // The players' own outputs. Elsewhere mpx_core's device layer has the
        // only one.
        if (isApple) 'native/pcm/src/mpx_pcm_output.c',
        'native/pcm/src/mpx_pcm_player.c',
        'native/pcm/third_party/sonic/sonic.c',
      ],
      includes: [
        'native/include',
        'native/pcm/include',
        'native/pcm/third_party/sonic',
      ],
      libraries: [
        if (os == OS.linux) ...['pthread', 'm'],
      ],
      flags: [
        // Only the path's functions leave the library, and what they do not
        // reach is left out of it.
        if (os != OS.windows) '-fvisibility=hidden',
        if (isApple) ...[
          for (final framework in [
            'AudioToolbox',
            'CoreFoundation',
            if (os == OS.macOS) 'CoreAudio',
          ]) ...['-framework', framework],
          '-Wl,-exported_symbol,_mpx_pcm_*',
          '-Wl,-dead_strip',
          '-Wl,-x',
        ],
        if (os == OS.linux) ...[
          '-ffunction-sections',
          '-fdata-sections',
          '-Wl,--gc-sections',
          '-Wl,--version-script=${map.toFilePath()}',
          '-Wl,-s',
        ],
        // Atomics of C11: Visual Studio 2022 has them from 17.5 on.
        if (os == OS.windows) ...['/std:c11', '/experimental:c11atomics'],
      ],
    ).run(input: input, output: output);

    if (os != OS.windows) return;
    output.dependencies.add(
      input.packageRoot.resolve('native/now_playing/windows/mpx_now_playing.h'),
    );
    await CBuilder.library(
      name: 'mpx_now_playing',
      assetName: 'src/now_playing/windows/windows_controls_symbols.dart',
      sources: ['native/now_playing/windows/mpx_now_playing.cc'],
      includes: ['native/include'],
      language: Language.cpp,
      // The WinRT headers take coroutines from it; before it they want ones the
      // compiler gave up.
      std: 'c++20',
      flags: ['/EHsc'],
      libraries: ['windowsapp', 'user32', 'shcore', 'shlwapi'],
    ).run(input: input, output: output);
  });
}

Future<void> _buildClipSound(
  BuildInput input,
  BuildOutputBuilder output,
) async {
  const folder = 'native/clip_sound';
  final os = input.config.code.targetOS;
  final isApple = os == OS.iOS || os == OS.macOS;
  final side = switch (os) {
    OS.android => 'android/mpx_clip_source.c',
    OS.iOS || OS.macOS => 'apple/mpx_clip_source.m',
    OS.windows => 'windows/mpx_clip_source.cc',
    _ => null,
  };
  if (side == null) return;

  final map = input.packageRoot.resolve('$folder/mpx_clip_sound.map');
  output.dependencies.addAll([
    map,
    input.packageRoot.resolve('$folder/include/mpx_clip_sound.h'),
    input.packageRoot.resolve('$folder/src/mpx_clip_source.h'),
  ]);
  await CBuilder.library(
    name: 'mpx_clip_sound',
    assetName: 'src/clip/clip_sound_symbols.dart',
    sources: ['$folder/src/mpx_clip_sound.c', '$folder/$side'],
    includes: ['$folder/include', '$folder/src'],
    language: isApple ? Language.objectiveC : Language.c,
    frameworks: [
      if (isApple) ...[
        'AVFoundation',
        'CoreAudio',
        'CoreFoundation',
        'CoreMedia',
        'Foundation',
      ],
    ],
    libraries: [
      if (os == OS.android) ...['mediandk', 'm'],
      if (os == OS.windows) ...['mfuuid', 'ole32'],
    ],
    flags: [
      if (os != OS.windows) '-fvisibility=hidden',
      if (isApple) ...[
        '-fobjc-arc',
        '-Wl,-exported_symbol,_mpx_clip_sound_*',
        '-Wl,-dead_strip',
        '-Wl,-x',
      ],
      if (os == OS.android) ...[
        '-ffunction-sections',
        '-fdata-sections',
        '-Wl,--gc-sections',
        '-Wl,--version-script=${map.toFilePath()}',
        '-Wl,-s',
      ],
      // The side of Windows is C++, and the shared part is both.
      if (os == OS.windows) ...['/TP', '/std:c++20', '/EHsc'],
    ],
  ).run(input: input, output: output);
}
