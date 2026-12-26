import 'package:flutter_test/flutter_test.dart';

import '../../support/swift_checks.dart';

/// The native side of the hands on iOS and macOS, over a session that writes
/// down what is asked of it and from which thread.
void main() {
  group('the hand, on a Mac', skip: SwiftChecks.skip, () {
    late SwiftChecks swift;
    setUpAll(() async => swift = await SwiftChecks.compile());
    tearDownAll(() => swift.close());

    for (final (name, check) in [
      (
        'sets everything off the main thread and never turns it off to change '
            'an option',
        'hold',
      ),
      (
        'V-06: stops the outputs, turns the sound off and rests where it is '
            'told',
        'rest',
      ),
      (
        'a refusal is an answer, a device that cannot be had is none, and what '
            'the system said is told',
        'refused',
      ),
      ('tells of each interruption once, and of its end', 'interruption'),
      (
        'an interruption while the sound is being given stands',
        'interrupted while asked',
      ),
      ('B-52: sets everything again after the sound service was lost', 'reset'),
      ('follows a headset that comes and goes', 'headset'),
      ('tells of another app that plays', 'another app'),
      ('pauses what is armed at once, whatever is busy', 'armed'),
      ('closed, it gives the sound back and is silent', 'closed'),
      ('knows a device that went away from one that was changed', 'devices'),
      ('watches the sensor only for a sound that was given', 'sensor'),
      ('speaks to one opener at a time, on the main thread', 'channel'),
    ]) {
      test(name, () async => expect(await swift.run(['sound', check]), isNull));
    }
  });
}
