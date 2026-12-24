import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// The folders of lib/src from the bottom layer up. A folder may import the
// layers under its own; the ones in one layer do not know each other.
const _layers = [
  {'policy', 'text', 'canvas', 'stroke'},
  {'surface'},
  {'color'},
  _engines,
  {'render'},
  {'session'},
  {'shell'},
  {'skin'},
  {'testing'},
];
const _engines = {'crop', 'adjust', 'paint', 'entities', 'cutout', 'video'};

final _directive = RegExp(
  r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

/// What is wrong with a file of [folder] that names the libraries of [uris].
List<String> _violations(String folder, Iterable<String> uris) {
  final layer = _layers.indexWhere((names) => names.contains(folder));
  return [
    for (final uri in uris)
      if (uri.startsWith('package:mpx_editor/src/'))
        if (uri.split('/')[2] case final other
            when other != folder &&
                !_layers.take(layer).any((names) => names.contains(other)))
          '$folder imports $other'
        else
          ...const <String>[]
      else if (uri.startsWith('package:mpx_') &&
          uri != 'package:mpx_core/mpx_core.dart')
        '$folder imports $uri'
      else if (uri.startsWith('..'))
        '$folder leaves its folder through $uri'
      else if (_engines.contains(folder) &&
          const {
            'package:flutter/widgets.dart',
            'package:flutter/material.dart',
            'package:flutter/cupertino.dart',
          }.contains(uri))
        'the engine $folder imports widgets',
  ];
}

Iterable<File> _dartFiles(String directory) => Directory(directory)
    .listSync(recursive: true)
    .whereType<File>()
    .where((file) => file.path.endsWith('.dart'));

String _posix(String path) => path.replaceAll(r'\', '/');

void main() {
  test('every folder of lib/src has its layer', () {
    final folders = {
      for (final entry in Directory('lib/src').listSync())
        _posix(entry.path).split('/').last,
    };

    expect(folders, {for (final layer in _layers) ...layer});
  });

  test('a folder imports only the layers under it, and only the core', () {
    expect([
      for (final file in _dartFiles('lib/src'))
        for (final violation in _violations(
          _posix(file.path).split('/')[2],
          _directive.allMatches(file.readAsStringSync()).map((m) => m[1]!),
        ))
          '${file.path}: $violation',
    ], isEmpty);
  });

  test('the check sees a sibling, a layer above, a package and a widget', () {
    expect(_violations('crop', ['package:mpx_editor/src/paint/a.dart']), [
      'crop imports paint',
    ]);
    expect(_violations('session', ['package:mpx_editor/src/shell/a.dart']), [
      'session imports shell',
    ]);
    expect(_violations('shell', ['package:mpx_player/mpx_player.dart']), [
      'shell imports package:mpx_player/mpx_player.dart',
    ]);
    expect(_violations('paint', ['package:flutter/widgets.dart']), [
      'the engine paint imports widgets',
    ]);
    expect(_violations('crop', ['../paint/a.dart']), hasLength(1));
    expect(
      _violations('session', [
        'package:mpx_core/mpx_core.dart',
        'package:mpx_editor/src/crop/a.dart',
        'session_part.dart',
      ]),
      isEmpty,
    );
  });

  test('every test file runs: its folder\'s suite calls it', () {
    final missing = <String>[];
    for (final file in _dartFiles('test')) {
      final path = _posix(file.path);
      if (!path.endsWith('_test.dart') || path == 'test/unit_test.dart') {
        continue;
      }
      final parts = path.split('/');
      final name = parts.last.substring(0, parts.last.length - '.dart'.length);
      final suite = parts.length == 2
          ? File('test/unit_test.dart')
          : File('test/${parts[1]}/${parts[1]}_suite.dart');
      if (!suite.existsSync() ||
          !suite.readAsStringSync().contains('$name.main')) {
        missing.add('$path is not called by ${suite.path}');
      }
    }

    expect(missing, isEmpty);
  });
}
