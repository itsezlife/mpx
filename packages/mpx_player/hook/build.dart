/// Builds the PCM path (`native/pcm`) into the code asset that
/// `lib/src/pcm/pcm_symbols.dart` binds to.
///
/// iOS and macOS only, from C sources with Xcode's compiler; no other app gets
/// anything from this hook.
library;

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final os = input.config.code.targetOS;
    if (os != OS.iOS && os != OS.macOS) return;

    await CBuilder.library(
      name: 'mpx_pcm',
      assetName: 'src/pcm/pcm_symbols.dart',
      sources: [
        'native/pcm/src/mpx_pcm_bytes.c',
        'native/pcm/src/mpx_pcm_output.c',
        'native/pcm/src/mpx_pcm_player.c',
        'native/pcm/third_party/sonic/sonic.c',
      ],
      includes: ['native/pcm/include', 'native/pcm/third_party/sonic'],
      flags: [
        for (final framework in [
          'AudioToolbox',
          'CoreFoundation',
          if (os == OS.macOS) 'CoreAudio',
        ]) ...['-framework', framework],
        // Only the path's functions leave the library, and what they do not
        // reach is left out of it.
        '-fvisibility=hidden',
        '-Wl,-exported_symbol,_mpx_pcm_*',
        '-Wl,-dead_strip',
        '-Wl,-x',
      ],
    ).run(input: input, output: output);
  });
}
