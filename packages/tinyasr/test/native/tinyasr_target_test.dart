import 'package:code_assets/code_assets.dart';
import 'package:test/test.dart';

// The hook is not part of lib/: it is reached by path.
import '../../hook/src/targets.dart';

void main() {
  group('TinyasrTarget.key', () {
    // The keys are the manifest's vocabulary: a change here silently orphans
    // every published artifact, so each is spelled out.
    final cases = <(TinyasrTarget, String)>[
      (const TinyasrTarget(OS.macOS, Architecture.arm64), 'macos-arm64'),
      (const TinyasrTarget(OS.macOS, Architecture.x64), 'macos-x64'),
      (
        const TinyasrTarget(OS.iOS, Architecture.arm64, sdk: IOSSdk.iPhoneOS),
        'ios-arm64',
      ),
      (
        const TinyasrTarget(
          OS.iOS,
          Architecture.arm64,
          sdk: IOSSdk.iPhoneSimulator,
        ),
        'ios-arm64-simulator',
      ),
      (
        const TinyasrTarget(
          OS.iOS,
          Architecture.x64,
          sdk: IOSSdk.iPhoneSimulator,
        ),
        'ios-x64-simulator',
      ),
      (const TinyasrTarget(OS.android, Architecture.arm64), 'android-arm64'),
      (const TinyasrTarget(OS.android, Architecture.arm), 'android-arm'),
      (const TinyasrTarget(OS.android, Architecture.x64), 'android-x64'),
      (const TinyasrTarget(OS.linux, Architecture.x64), 'linux-x64'),
      (const TinyasrTarget(OS.linux, Architecture.arm64), 'linux-arm64'),
      (const TinyasrTarget(OS.windows, Architecture.x64), 'windows-x64'),
    ];

    for (final (target, key) in cases) {
      test('is $key', () {
        expect(target.key, key);
      });
    }

    for (final (target, key) in cases) {
      test('$key names its target back', () {
        final back = TinyasrTarget.fromKey(key);
        expect(back, isNotNull);
        expect(
          (back!.os, back.arch, back.sdk),
          (target.os, target.arch, target.sdk),
        );
        expect(back.key, key);
      });
    }

    test('fromKey knows exactly the published keys, in a stable order', () {
      expect(TinyasrTarget.keys, [for (final (_, key) in cases) key]);
      expect(TinyasrTarget.fromKey('plan9-x64'), isNull);
    });

    test('is null for a target the manifest has no key for', () {
      expect(const TinyasrTarget(OS.linux, Architecture.ia32).key, isNull);
      expect(const TinyasrTarget(OS.iOS, Architecture.arm64).key, isNull);
    });
  });

  group('TinyasrTarget.rustTriple', () {
    const ios = TinyasrTarget(OS.iOS, Architecture.arm64, sdk: IOSSdk.iPhoneOS);
    const iosSim = TinyasrTarget(
      OS.iOS,
      Architecture.arm64,
      sdk: IOSSdk.iPhoneSimulator,
    );
    const iosX64Sim = TinyasrTarget(
      OS.iOS,
      Architecture.x64,
      sdk: IOSSdk.iPhoneSimulator,
    );
    // Each triple is spelled out: cargo and rustup know these names, and a
    // typo only shows up as a failed build on that one target.
    final cases = <(TinyasrTarget, String)>[
      (
        const TinyasrTarget(OS.macOS, Architecture.arm64),
        'aarch64-apple-darwin',
      ),
      (const TinyasrTarget(OS.macOS, Architecture.x64), 'x86_64-apple-darwin'),
      (ios, 'aarch64-apple-ios'),
      (iosSim, 'aarch64-apple-ios-sim'),
      (iosX64Sim, 'x86_64-apple-ios'),
      (
        const TinyasrTarget(OS.android, Architecture.arm64),
        'aarch64-linux-android',
      ),
      (
        const TinyasrTarget(OS.android, Architecture.x64),
        'x86_64-linux-android',
      ),
      (
        const TinyasrTarget(OS.linux, Architecture.x64),
        'x86_64-unknown-linux-gnu',
      ),
      (
        const TinyasrTarget(OS.linux, Architecture.arm64),
        'aarch64-unknown-linux-gnu',
      ),
      (
        const TinyasrTarget(OS.windows, Architecture.x64),
        'x86_64-pc-windows-msvc',
      ),
    ];
    for (final (target, triple) in cases) {
      test('${target.key} is $triple', () {
        expect(target.rustTriple, triple);
      });
    }

    test('is null where no library ships', () {
      // Android 32-bit x86 is not supported; neither is an iOS target
      // without an SDK, nor an architecture with no key.
      expect(
        const TinyasrTarget(OS.android, Architecture.ia32).rustTriple,
        isNull,
      );
      expect(
        const TinyasrTarget(OS.iOS, Architecture.arm64).rustTriple,
        isNull,
      );
      expect(
        const TinyasrTarget(OS.macOS, Architecture.ia32).rustTriple,
        isNull,
      );
    });
  });

  group('TinyasrTarget.libraryFileName', () {
    test('is the platform shape of the crate name', () {
      String name(OS os, [IOSSdk? sdk]) =>
          TinyasrTarget(os, Architecture.arm64, sdk: sdk).libraryFileName;
      expect(name(OS.macOS), 'libtinyasr_ffi.dylib');
      expect(name(OS.iOS, IOSSdk.iPhoneOS), 'libtinyasr_ffi.dylib');
      expect(name(OS.android), 'libtinyasr_ffi.so');
      expect(name(OS.linux), 'libtinyasr_ffi.so');
      expect(name(OS.windows), 'tinyasr_ffi.dll');
    });
  });

  group('TinyasrTarget.buildableOn', () {
    // Rows: the target; columns: the host OS. The rule: Apple targets need
    // a Mac (the SDK), Android needs only the NDK, Linux and Windows build
    // natively.
    const mac = TinyasrTarget(OS.macOS, Architecture.arm64);
    const ios = TinyasrTarget(OS.iOS, Architecture.arm64, sdk: IOSSdk.iPhoneOS);
    const android = TinyasrTarget(OS.android, Architecture.arm64);
    const linuxX64 = TinyasrTarget(OS.linux, Architecture.x64);
    const linuxArm = TinyasrTarget(OS.linux, Architecture.arm64);
    const windows = TinyasrTarget(OS.windows, Architecture.x64);

    final table = <String, (TinyasrTarget, OS, Architecture, bool)>{
      'macOS from a Mac': (mac, OS.macOS, Architecture.arm64, true),
      'macOS from Linux': (mac, OS.linux, Architecture.x64, false),
      'iOS from a Mac': (ios, OS.macOS, Architecture.x64, true),
      'iOS from Windows': (ios, OS.windows, Architecture.x64, false),
      'Android from a Mac': (android, OS.macOS, Architecture.arm64, true),
      'Android from Linux': (android, OS.linux, Architecture.x64, true),
      'Android from Windows': (android, OS.windows, Architecture.x64, true),
      'Linux x64 from Linux x64': (linuxX64, OS.linux, Architecture.x64, true),
      'Linux arm64 from Linux x64': (
        linuxArm,
        OS.linux,
        Architecture.x64,
        false,
      ),
      'Linux x64 from a Mac': (linuxX64, OS.macOS, Architecture.arm64, false),
      'Windows from Windows': (windows, OS.windows, Architecture.x64, true),
      'Windows from Linux': (windows, OS.linux, Architecture.x64, false),
      'no triple': (
        const TinyasrTarget(OS.android, Architecture.ia32),
        OS.macOS,
        Architecture.arm64,
        false,
      ),
    };
    table.forEach((name, row) {
      final (target, os, arch, expected) = row;
      test(name, () {
        expect(target.buildableOn(hostOs: os, hostArch: arch), expected);
      });
    });
  });

  group('TinyasrTarget.toString', () {
    test('names os, architecture and sdk for a log line', () {
      expect(
        const TinyasrTarget(
          OS.iOS,
          Architecture.x64,
          sdk: IOSSdk.iPhoneSimulator,
        ).toString(),
        allOf(contains('ios'), contains('x64'), contains('iphonesimulator')),
      );
    });
  });
}
