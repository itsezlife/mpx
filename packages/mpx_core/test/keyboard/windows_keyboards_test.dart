import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/src/keyboard/windows_keyboard_source.dart';
import 'package:mpx_core/src/keyboard/windows_keyboards.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'this machine has a keyboard, and its language is known',
    () {
      final keyboards = WindowsKeyboards();
      final report = keyboards.report();
      expect(report.current, isNotNull);
      expect(report.all, isNotEmpty);
      expect(report.all, contains(report.current));
      final languages = PlatformKeyboardLanguages.over(
        WindowsKeyboardSource(keyboards.report),
      );
      addTearDown(languages.dispose);
      expect(languages.value, isNotEmpty);
    },
    skip: Platform.isWindows ? false : 'asks Windows',
  );
}
