/// Writes the hash of the library's sources, by which a prebuilt is known to
/// be of them. From the package root:
///
/// ```sh
/// dart native/tool/source_hash.dart
/// ```
library;

import 'dart:io';

import '../../hook/src/source_hash.dart';

void main() => stdout.write(
  computeSourceHash(File.fromUri(Platform.script).parent.parent),
);
