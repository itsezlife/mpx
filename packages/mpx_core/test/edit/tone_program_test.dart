import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

import '../support/gles.dart';

const _assets = 'android/src/main/assets/mpx';

String _read(String path) => File(path).readAsStringSync();

/// The bodies of the functions in [source] by their names, without comments
/// and spacing.
Map<String, String> _functions(String source) {
  final plain = source.replaceAll(RegExp('//.*'), '');
  return {
    for (final match in RegExp(
      r'^(\w+ (\w+)\([^)]*\) \{(?:.*\}$|[\s\S]*?^\}))',
      multiLine: true,
    ).allMatches(plain))
      match[2]!: match[1]!.replaceAll(RegExp(r'\s+'), ' '),
  };
}

List<String> _uniforms(String source) => [
  for (final match in RegExp(
    r'^uniform (\w+ \w+);',
    multiLine: true,
  ).allMatches(source))
    match[1]!,
];

/// The cases every chain is held to, and each tool at its ends.
final Map<String, AdjustPart> _cases = {
  ...VideoToneParity.cases,
  for (final tool in VideoTone.support.tools)
    for (final value in [if (tool.signed) tool.min, tool.max])
      '${tool.name} at its end, $value': AdjustPart(values: {tool: value}),
};

/// A picture that walks through the whole colour cube, black and white in it.
PixelImage _chart() {
  const size = MediaDimensions(96, 72);
  final rgba = Uint8List(size.width * size.height * 4);
  for (var index = 0; index < size.width * size.height; index++) {
    rgba.setAll(index * 4, [
      index * 73 % 256,
      index * 151 % 256,
      index * 199 % 256,
      255,
    ]);
  }
  rgba.setAll(4, [255, 255, 255, 255]);
  return PixelImage(size: size, rgba: rgba);
}

void main() {
  final fragment = _read('$_assets/tone.frag');
  final vertex = _read('$_assets/tone.vert');
  final photo = _read('../mpx_editor/lib/shaders/tone.frag');

  test('has the formulas of the photo, word for word', () {
    const grain = {
      'blockOf',
      'rest289',
      'shuffle',
      'slope',
      'noiseAt',
      'grain',
    };
    final expected = _functions(photo)
      ..removeWhere((name, _) => name == 'main' || grain.contains(name));
    expect(expected, hasLength(10));
    expect(_functions(fragment)..remove('main'), expected);
  });

  test('applies the tools in the order of the photo', () {
    List<String> steps(String source) => [
      for (final match in RegExp(
        r'c = (\w+)\(',
      ).allMatches(_functions(source)['main']!))
        if (match[1] != 'grain') match[1]!,
    ];
    expect(steps(photo), hasLength(greaterThan(8)));
    expect(steps(fragment), steps(photo));
  });

  test('takes the numbers of ToneValues in their order', () {
    const photoOnly = {'vec2 uSize', 'vec2 uCells', 'float uGrain'};
    expect(
      _uniforms(fragment),
      _uniforms(photo).where((uniform) => !photoOnly.contains(uniform)),
    );
  });

  for (final version in [2, 3]) {
    final found = Gles.open(version: version);
    final skip = found == null ? 'no OpenGL ES on this machine' : null;
    found?.close();
    group('drawn with OpenGL ES $version', () {
      late Gles gles;
      setUp(() => gles = Gles.open(version: version)!);
      tearDown(() => gles.close());

      PixelImage draw(
        PixelImage picture,
        List<double> floats, {
        Uint8List? curves,
      }) => gles.draw(
        vertex: vertex,
        fragment: fragment,
        picture: picture,
        table: PixelImage(
          size: const MediaDimensions(
            ToneCurveTable.width,
            ToneCurveTable.height,
          ),
          rgba:
              curves ??
              Uint8List(ToneCurveTable.width * ToneCurveTable.height * 4),
        ),
        uniforms: {
          'uShadows': [floats[0]],
          'uHighlights': [floats[1]],
          'uContrast': [floats[2]],
          'uFade': [floats[3]],
          'uSaturation': [floats[4]],
          'uShadowsTint': floats.sublist(5, 9),
          'uHighlightsTint': floats.sublist(9, 13),
          'uExposure': [floats[13]],
          'uWarmth': [floats[14]],
          'uVignette': [floats[16]],
          'uCurves': [if (curves == null) 0 else 1],
        },
      );

      // A player draws through the program also when nothing is changed.
      test('no change leaves every byte', () {
        final picture = _chart();
        final untouched = ToneValues.of(AdjustPart()).toFloats();
        expect(draw(picture, untouched).rgba, picture.rgba);
      });

      for (final MapEntry(key: name, value: part) in _cases.entries) {
        test('$name is within 1 of the reference', () {
          final picture = _chart();
          final tone = VideoTone.of(part)!;
          final drawn = draw(picture, tone.values, curves: tone.curves);

          final expected = VideoToneParity.expected(picture, part);
          var most = 0;
          for (var index = 0; index < drawn.rgba.length; index++) {
            final off = (drawn.rgba[index] - expected.rgba[index]).abs();
            if (off > most) most = off;
          }
          expect(most, lessThanOrEqualTo(1));
        });
      }
    }, skip: skip);
  }
}
