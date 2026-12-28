/// Builds the desktop's sound device layer (`native/device`) into the code
/// asset that `lib/src/sound/device/device_symbols.dart` binds to.
///
/// Windows and Linux only: a phone's app gets nothing from this hook, and the
/// web asks for no code assets. macOS has a system player and gets it only in
/// an app whose pubspec says so, which is how this repo tests it on a Mac:
///
/// ```yaml
/// hooks:
///   user_defines:
///     mpx_core:
///       sound_device_layer: true
/// ```
library;

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final os = input.config.code.targetOS;
    final isBuilt = switch (os) {
      OS.windows || OS.linux => true,
      OS.macOS => input.userDefines['sound_device_layer'] == true,
      _ => false,
    };
    if (!isBuilt) return;

    final map = input.packageRoot.resolve('native/device/mpx_sound_device.map');
    output.dependencies.add(map);
    await CBuilder.library(
      name: 'mpx_sound_device',
      assetName: 'src/sound/device/device_symbols.dart',
      sources: ['native/device/src/mpx_sound_device.c'],
      includes: [
        'native/device/include',
        'native/device/third_party/miniaudio',
      ],
      libraries: [
        if (os == OS.linux) ...['dl', 'pthread', 'm'],
      ],
      flags: [
        // Only the layer's functions leave the library, and what they do not
        // reach is left out of it.
        if (os != OS.windows) '-fvisibility=hidden',
        if (os == OS.macOS) ...[
          '-Wl,-exported_symbol,_mpx_sound_*',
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
      ],
    ).run(input: input, output: output);
  });
}
