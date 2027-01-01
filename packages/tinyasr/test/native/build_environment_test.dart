import 'package:code_assets/code_assets.dart';
import 'package:test/test.dart';

// The hook is not part of lib/: it is reached by path.
import '../../hook/src/android_ndk.dart';
import '../../hook/src/build_environment.dart';
import '../../hook/src/targets.dart';

const _bin = '/n/toolchains/llvm/prebuilt/darwin-x86_64/bin';
const _pageFlag = '-C\x1flink-arg=-Wl,-z,max-page-size=16384';
const _headerPad = '-C\x1flink-arg=-Wl,-headerpad_max_install_names';
const _remap = '--remap-path-prefix=/p/native=tinyasr';
final _crate = Uri.directory('/p/native', windows: false);

AndroidNdk _ndk() => findAndroidNdk(
  environment: {'ANDROID_NDK_HOME': '/n'},
  hostOs: OS.macOS,
  files: NdkFiles(
    isDirectory: (path) => path == _bin,
    list: (path) => [
      'llvm-ar',
      for (final api in [21, 24, 35]) ...[
        'aarch64-linux-android$api-clang',
        'armv7a-linux-androideabi$api-clang',
        'x86_64-linux-android$api-clang',
      ],
    ],
  ),
);

Map<String, String> _android(Architecture arch, {int api = 24}) =>
    cargoBuildEnvironment(
      target: TinyasrTarget(OS.android, arch, androidApi: api),
      crate: _crate,
      ndk: _ndk(),
    );

void main() {
  group('cargoBuildEnvironment for Android', () {
    test('names the NDK linker and archiver of the arm64 triple', () {
      final env = _android(Architecture.arm64);

      expect(
        env['CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER'],
        '$_bin/aarch64-linux-android24-clang',
      );
      expect(env['CARGO_TARGET_AARCH64_LINUX_ANDROID_AR'], '$_bin/llvm-ar');
    });

    test('names them for the x86_64 triple at the requested API level', () {
      final env = _android(Architecture.x64, api: 35);

      expect(
        env['CARGO_TARGET_X86_64_LINUX_ANDROID_LINKER'],
        '$_bin/x86_64-linux-android35-clang',
      );
      expect(env['CARGO_TARGET_X86_64_LINUX_ANDROID_AR'], '$_bin/llvm-ar');
    });

    test('links armv7 with the clang the NDK names armv7a, under the rust '
        'triple\'s variable', () {
      final env = _android(Architecture.arm);

      expect(
        env['CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_LINKER'],
        '$_bin/armv7a-linux-androideabi24-clang',
      );
      expect(env['CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_AR'], '$_bin/llvm-ar');
    });

    test('always asks for 16 KB pages', () {
      expect(
        _android(Architecture.arm64)['CARGO_ENCODED_RUSTFLAGS'],
        '$_pageFlag\x1f$_remap',
      );
    });

    test('armv7 is built with NEON, which the library\'s kernels are', () {
      expect(
        _android(Architecture.arm)['CARGO_ENCODED_RUSTFLAGS'],
        '$_pageFlag\x1f-C\x1ftarget-feature=+neon\x1f$_remap',
      );
    });

    test('an Android build without an NDK is a programming error', () {
      expect(
        () => cargoBuildEnvironment(
          target: const TinyasrTarget(OS.android, Architecture.arm64),
          crate: _crate,
        ),
        throwsArgumentError,
      );
    });
  });

  group('cargoBuildEnvironment for Apple targets', () {
    test('iOS sets the deployment target from the hook configuration', () {
      final env = cargoBuildEnvironment(
        target: const TinyasrTarget(
          OS.iOS,
          Architecture.arm64,
          sdk: IOSSdk.iPhoneOS,
          iosVersion: 13,
        ),
        crate: _crate,
      );

      expect(env, {
        'IPHONEOS_DEPLOYMENT_TARGET': '13.0',
        'CARGO_ENCODED_RUSTFLAGS': '$_headerPad\x1f$_remap',
      });
    });

    test('iOS without a configured version leaves the default', () {
      final env = cargoBuildEnvironment(
        target: const TinyasrTarget(
          OS.iOS,
          Architecture.x64,
          sdk: IOSSdk.iPhoneSimulator,
        ),
        crate: _crate,
      );

      expect(env, {'CARGO_ENCODED_RUSTFLAGS': '$_headerPad\x1f$_remap'});
    });

    // The Flutter tool rewrites a bundled dylib's install name to a path in
    // the app's build folder, which install_name_tool refuses without room
    // in the load commands: a long checkout path broke `flutter test`.
    test('macOS leaves room to rewrite install names', () {
      expect(
        cargoBuildEnvironment(
          target: const TinyasrTarget(OS.macOS, Architecture.arm64),
          crate: _crate,
        ),
        {'CARGO_ENCODED_RUSTFLAGS': '$_headerPad\x1f$_remap'},
      );
    });
  });

  test('Windows takes the C runtime in, which an app may not ship', () {
    expect(
      cargoBuildEnvironment(
        target: const TinyasrTarget(OS.windows, Architecture.x64),
        crate: _crate,
      ),
      {
        'CARGO_ENCODED_RUSTFLAGS':
            '-C\x1ftarget-feature=+crt-static\x1f$_remap',
      },
    );
  });

  test('Linux keeps the folders of the machine out and no more', () {
    expect(
      cargoBuildEnvironment(
        target: const TinyasrTarget(OS.linux, Architecture.x64),
        crate: _crate,
      ),
      {'CARGO_ENCODED_RUSTFLAGS': _remap},
    );
  });
}
