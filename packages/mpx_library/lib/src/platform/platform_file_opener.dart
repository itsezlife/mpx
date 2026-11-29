import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_library/src/open/file_opener.dart';
import 'package:mpx_library/src/platform/file_opener_vm.dart'
    if (dart.library.js_interop) 'package:mpx_library/src/platform/file_opener_js.dart'
    as environment_specific;
import 'package:mpx_library/src/platform/platform_media_library.dart';
import 'package:mpx_library/src/platform/save_platform.dart';
import 'package:mpx_library/src/platform/save_writer_vm.dart'
    if (dart.library.js_interop) 'package:mpx_library/src/platform/save_writer_js.dart'
    as save_environment;

/// The [FileOpener] of the platform the app runs on.
///
/// Android, iOS and macOS open over the plugin's method channel (the native
/// side makes the named copy and starts the viewer); Windows and Linux start
/// the system's own commands from Dart; the web and any other platform
/// answer [FileOpenResult.unavailable]. The platform is resolved by the
/// saver's rule (a desktop only on its own OS), so a saver and an opener of
/// one app never disagree.
abstract final class PlatformFileOpener {
  /// The opener of this platform, over the plugin's [methods] channel.
  static FileOpener create({
    MethodChannel methods = PlatformMediaLibrary.methodsChannel,
  }) => over(platform: save_environment.$savePlatform(), methods: methods);

  /// The opener of [platform], for a test that drives another platform's
  /// rules over its own [methods] channel.
  @visibleForTesting
  static FileOpener over({
    required SavePlatform platform,
    MethodChannel methods = PlatformMediaLibrary.methodsChannel,
  }) => switch (platform) {
    SavePlatform.android ||
    SavePlatform.ios ||
    SavePlatform.macos => _ChannelFileOpener(methods, platform),
    SavePlatform.windows ||
    SavePlatform.linux ||
    SavePlatform.web ||
    SavePlatform.other => environment_specific.$createFileOpener(platform),
  };
}

/// Android, iOS and macOS: the native side answers `opened`, `noHandler`
/// or `missing`.
final class _ChannelFileOpener implements FileOpener {
  _ChannelFileOpener(this._methods, this._platform);

  final MethodChannel _methods;
  final SavePlatform _platform;

  @override
  bool get canReveal => _platform == SavePlatform.macos;

  @override
  Future<FileOpenResult> open(
    String path, {
    required String name,
    required String mimeType,
  }) => _call('openFile', {
    'path': path,
    'name': name,
    'mimeType': mimeType,
  }, mimeType: mimeType);

  @override
  Future<FileOpenResult> reveal(String path) async {
    if (!canReveal) {
      return FileOpenOp.report(
        FileOpenResult.unavailable,
        platform: _platform.name,
        reveal: true,
      );
    }
    return _call('revealFile', {'path': path});
  }

  Future<FileOpenResult> _call(
    String method,
    Map<String, Object> arguments, {
    String? mimeType,
  }) async {
    final reveal = mimeType == null;
    try {
      final answer = await _methods.invokeMethod<String>(method, arguments);
      return FileOpenOp.report(
        switch (answer) {
          'opened' => FileOpenResult.opened,
          'noHandler' => FileOpenResult.noHandler,
          'missing' => FileOpenResult.missing,
          _ => FileOpenResult.unavailable,
        },
        platform: _platform.name,
        reveal: reveal,
        mimeType: mimeType,
      );
      // The message is native text that can hold the path: the code alone
      // is reported.
    } on PlatformException catch (error) {
      return FileOpenOp.report(
        FileOpenResult.unavailable,
        platform: _platform.name,
        reveal: reveal,
        mimeType: mimeType,
        code: error.code,
      );
    } on MissingPluginException {
      return FileOpenOp.report(
        FileOpenResult.unavailable,
        platform: _platform.name,
        reveal: reveal,
        mimeType: mimeType,
        code: 'noPlugin',
      );
    }
  }
}
