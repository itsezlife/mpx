import 'dart:js_interop';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

@JS('navigator.languages')
external JSArray<JSString> get _languages;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('this browser tells its languages, the preferred one first', () {
    final languages = PlatformKeyboardLanguages();
    addTearDown(languages.dispose);
    final told = [for (final tag in _languages.toDart) tag.toDart];
    expect(told, isNotEmpty);
    expect(
      languages.value.first.languageCode,
      told.first.split('-').first.toLowerCase(),
    );
    expect(languages.value, everyElement(isA<Locale>()));
  });
}
