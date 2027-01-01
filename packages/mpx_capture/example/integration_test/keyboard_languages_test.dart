import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';

/// The languages of this device's keyboards, over the real system.
///
/// `--dart-define=LANGUAGES=en,ru` names those the device is set up with.
/// `--dart-define=SWITCH=true` waits up to a minute for somebody to go over to
/// another keyboard.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const expected = String.fromEnvironment('LANGUAGES');
  const waitsForSwitch = bool.fromEnvironment('SWITCH');

  late PlatformKeyboardLanguages keyboards;
  setUp(() => keyboards = PlatformKeyboardLanguages());
  tearDown(() => keyboards.dispose());

  Future<void> waitFor(
    WidgetTester tester,
    bool Function() holds, {
    Duration within = const Duration(seconds: 10),
  }) async {
    final watch = Stopwatch()..start();
    while (!holds() && watch.elapsed < within) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  void checkLanguages() {
    expect(keyboards.value, isNotEmpty);
    if (expected.isEmpty) return;
    expect({
      for (final language in keyboards.value) language.languageCode,
    }, expected.split(',').toSet());
  }

  testWidgets('are known without a field', (tester) async {
    await waitFor(tester, () => keyboards.value.isNotEmpty);
    checkLanguages();
  });

  testWidgets('are known while a field is typed into, and tell a switch', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SafeArea(child: TextField(autofocus: true))),
      ),
    );
    await waitFor(
      tester,
      () => tester.view.viewInsets.bottom > 0,
      within: const Duration(seconds: 5),
    );
    await waitFor(tester, () => keyboards.value.isNotEmpty);
    checkLanguages();
    if (!waitsForSwitch) return;
    final before = keyboards.value.first;
    await waitFor(
      tester,
      () => keyboards.value.first != before,
      within: const Duration(minutes: 1),
    );
    expect(keyboards.value.first, isNot(before));
    checkLanguages();
  });
}
