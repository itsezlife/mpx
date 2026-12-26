import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a host takes the core and nothing else with it', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final dependencies = pubspec
        .split(RegExp(r'^dependencies:$', multiLine: true))[1]
        .split(RegExp(r'^\w', multiLine: true))
        .first;
    final names = RegExp(
      r'^  (\w+):',
      multiLine: true,
    ).allMatches(dependencies).map((match) => match[1]);
    expect(names, {'flutter', 'flutter_test', 'meta', 'mpx_core'});
  });
}
