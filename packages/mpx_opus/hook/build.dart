/// Builds libopus, libogg and opusfile (`native/third_party`, unchanged) with
/// the wrapper over them (`native/src`) into the one code asset that
/// `lib/src/binding/opus_symbols.dart` binds to.
///
/// C sources in the package and the platform's C toolchain (the system
/// compiler on macOS and Linux, Xcode's for iOS, the NDK's for Android, MSVC
/// on Windows): no download and no prebuilt binaries. Web builds ask for no
/// code assets.
library;

import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

const _thirdParty = 'native/third_party';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final os = input.config.code.targetOS;

    final sources = [
      for (final file in Directory.fromUri(
        input.packageRoot.resolve('$_thirdParty/'),
      ).listSync(recursive: true))
        if (file is File && file.path.endsWith('.c')) file.uri,
    ]..sort((a, b) => a.path.compareTo(b.path));
    output.dependencies
      ..addAll(sources)
      ..add(input.packageRoot.resolve('native/mpx_opus.map'))
      ..add(input.packageRoot.resolve('native/src/mpx_opus_pages.h'));

    // The compiler reads the many files from a list: on Windows a command that
    // names them all is longer than the shell takes.
    final list = File.fromUri(input.outputDirectory.resolve('sources.rsp'));
    await list.create(recursive: true);
    await list.writeAsString(
      [
        for (final source in sources)
          '"${source.toFilePath().replaceAll(r'\', '/')}"',
      ].join('\n'),
    );

    await CBuilder.library(
      name: 'mpx_opus',
      assetName: 'src/binding/opus_symbols.dart',
      sources: [
        'native/src/mpx_opus_decoder.c',
        'native/src/mpx_opus_editor.c',
        'native/src/mpx_opus_encoder.c',
        'native/src/mpx_opus_pages.c',
      ],
      includes: [
        'native/config',
        'native/include',
        for (final part in ['include', 'celt', 'silk', 'silk/float', 'src', ''])
          '$_thirdParty/opus/$part',
        '$_thirdParty/ogg/include',
        '$_thirdParty/opusfile/include',
        // The editor reads the library's own state of a file.
        '$_thirdParty/opusfile/src',
      ],
      defines: {'HAVE_CONFIG_H': null},
      libraries: [if (os == OS.linux || os == OS.android) 'm'],
      flags: [
        '@${list.path.replaceAll(r'\', '/')}',
        // Only the wrapper's functions leave the library, and what they do not
        // reach is left out of it.
        if (os != OS.windows) '-fvisibility=hidden',
        if (os == OS.iOS || os == OS.macOS) ...[
          '-Wl,-exported_symbol,_mpx_opus_*',
          '-Wl,-dead_strip',
          '-Wl,-x',
        ],
        if (os == OS.linux || os == OS.android) ...[
          '-ffunction-sections',
          '-fdata-sections',
          '-Wl,--gc-sections',
          '-Wl,--version-script='
              '${input.packageRoot.resolve('native/mpx_opus.map').toFilePath()}',
          '-Wl,-s',
        ],
      ],
    ).run(input: input, output: output);
  });
}
