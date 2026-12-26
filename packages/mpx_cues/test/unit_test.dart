/// Every test file of the package, run as one: one compile and one process
/// instead of one per file. A new `*_test.dart` is imported here and its
/// `main` called inside a group of its own; the files share the process, so a
/// test that changes global state restores it.
library;

import 'package:flutter_test/flutter_test.dart';

import 'haptic/haptic_player_test.dart' as haptic_player_test;
import 'package_test.dart' as package_test;
import 'sample/mixed_sample_hands_test.dart' as mixed_sample_hands_test;
import 'sample/policy_sample_player_test.dart' as policy_sample_player_test;
import 'sample/sample_contracts_test.dart' as sample_contracts_test;
import 'sample/sample_policies_test.dart' as sample_policies_test;
import 'web_compile_test.dart' as web_compile_test;

void main() {
  group('haptic_player_test', haptic_player_test.main);
  group('mixed_sample_hands_test', mixed_sample_hands_test.main);
  group('package_test', package_test.main);
  group('policy_sample_player_test', policy_sample_player_test.main);
  group('sample_contracts_test', sample_contracts_test.main);
  group('sample_policies_test', sample_policies_test.main);
  group('web_compile_test', web_compile_test.main);
}
