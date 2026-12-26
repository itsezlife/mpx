/// Every test file of the package, run as one: one compile and one process
/// instead of one per file. A new `*_test.dart` is imported here and its
/// `main` called inside a group of its own; the files share the process, so a
/// test that changes global state restores it.
library;

import 'package:flutter_test/flutter_test.dart';

import 'conformance_test.dart' as conformance_test;
import 'damaged_file_test.dart' as damaged_file_test;
import 'editing_layout_test.dart' as editing_layout_test;
import 'file_layout_test.dart' as file_layout_test;
import 'libopus_codec_contract_test.dart' as libopus_codec_contract_test;
import 'libopus_codec_test.dart' as libopus_codec_test;
import 'native_sound_file_test.dart' as native_sound_file_test;
import 'streamed_sound_file_test.dart' as streamed_sound_file_test;
import 'web_compile_test.dart' as web_compile_test;

void main() {
  group('conformance_test', conformance_test.main);
  group('damaged_file_test', damaged_file_test.main);
  group('editing_layout_test', editing_layout_test.main);
  group('file_layout_test', file_layout_test.main);
  group('libopus_codec_contract_test', libopus_codec_contract_test.main);
  group('libopus_codec_test', libopus_codec_test.main);
  group('native_sound_file_test', native_sound_file_test.main);
  group('streamed_sound_file_test', streamed_sound_file_test.main);
  group('web_compile_test', web_compile_test.main);
}
