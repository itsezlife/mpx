@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/testing.dart';

void main() {
  NativeSoundFilesContract.runStreamed(
    () => NativeSoundFilesHarness(
      files: FakeNativeSoundFiles(),
      sound: Uint8List.sublistView(
        Float32List.fromList([
          for (var i = 0; i < 9600; i++) math.sin(i * i / 40000),
        ]),
      ),
      broken: Uint8List(0),
    ),
  );
}
