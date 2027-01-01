import 'package:test/test.dart';

// The hook is not part of lib/: it is reached by path.
import '../../hook/src/cargo_build.dart';

void main() {
  group('missingTargetHint', () {
    test(
      'suggests rustup target add when cargo says the target is missing',
      () {
        for (final output in [
          "error[E0463]: can't find crate for `core`",
          'note: the `x86_64-apple-darwin` target may not be installed',
        ]) {
          expect(
            missingTargetHint(output, 'x86_64-apple-darwin'),
            'rustup target add x86_64-apple-darwin',
          );
        }
      },
    );

    test('has nothing to add for any other failure', () {
      expect(missingTargetHint('error: linker failed', 'a-b'), isNull);
    });
  });

  group('findCargo', () {
    test('prefers a cargo on PATH', () {
      final found = findCargo(
        environment: {'PATH': '/a:/b', 'HOME': '/home/u'},
        fileExists: {'/b/cargo', '/home/u/.cargo/bin/cargo'}.contains,
      );

      expect(found, '/b/cargo');
    });

    test('falls back to the rustup install under CARGO_HOME', () {
      final found = findCargo(
        environment: {'PATH': '/a', 'CARGO_HOME': '/ch'},
        fileExists: {'/ch/bin/cargo'}.contains,
      );

      expect(found, '/ch/bin/cargo');
    });

    test('falls back to ~/.cargo/bin when PATH has none', () {
      final found = findCargo(
        environment: {'PATH': '/a', 'HOME': '/home/u'},
        fileExists: {'/home/u/.cargo/bin/cargo'}.contains,
      );

      expect(found, '/home/u/.cargo/bin/cargo');
    });

    test('falls back to the folder Windows calls the user\'s', () {
      final found = findCargo(
        environment: {'PATH': '/a', 'USERPROFILE': '/u'},
        fileExists: (path) => path.startsWith('/u/.cargo/bin/cargo'),
      );

      expect(found, startsWith('/u/.cargo/bin/cargo'));
    });

    test('fails with how to install Rust when nothing is found', () {
      expect(
        () => findCargo(
          environment: {'PATH': '/a', 'HOME': '/home/u'},
          fileExists: (_) => false,
        ),
        throwsA(
          isA<CargoNotFound>().having(
            (e) => e.toString(),
            'message',
            allOf(contains('rustup.rs'), contains('PATH')),
          ),
        ),
      );
    });
  });
}
