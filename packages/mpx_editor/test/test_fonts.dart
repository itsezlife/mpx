import 'dart:io';

import 'package:flutter/services.dart';

/// Fonts with real letters, from the Flutter SDK; the test font has only
/// boxes.
abstract final class TestFonts {
  /// Loads the SDK's font [files] under a [family] of the test's own.
  static Future<void> load(String family, List<String> files) {
    final fonts =
        '${Platform.environment['FLUTTER_ROOT']}'
        '/bin/cache/artifacts/material_fonts';
    final loader = FontLoader(family);
    for (final file in files) {
      final bytes = File('$fonts/$file.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    return loader.load();
  }
}
