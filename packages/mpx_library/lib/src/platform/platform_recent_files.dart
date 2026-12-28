import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_library/src/files/folder_recent_files.dart';
import 'package:mpx_library/src/files/recent_files.dart';
import 'package:mpx_library/src/platform/android_storage_reader.dart';
import 'package:mpx_library/src/platform/platform_media_library.dart';
import 'package:mpx_library/src/platform/save_platform.dart';
import 'package:mpx_library/src/platform/save_writer_vm.dart'
    if (dart.library.js_interop) 'package:mpx_library/src/platform/save_writer_js.dart'
    as environment_specific;

/// The device's own [RecentFiles].
///
/// On Android, the files directly in the public Downloads folder, and in the
/// folders the host names, of which the system shows the app what it may
/// read: with scoped storage the app's own downloads and the media it has
/// access to, more with all-files access. Nothing is asked. No other platform
/// has a local source.
abstract final class PlatformRecentFiles {
  /// The local source of this platform, null where there is none; [folders]
  /// are absolute paths read beside Downloads.
  static RecentFiles? create({List<String> folders = const []}) =>
      over(platform: environment_specific.$savePlatform(), folders: folders);

  /// The local source of [platform], for a test that drives another
  /// platform's rules over its own [methods] channel.
  @visibleForTesting
  static RecentFiles? over({
    required SavePlatform platform,
    List<String> folders = const [],
    MethodChannel methods = PlatformMediaLibrary.methodsChannel,
  }) => switch (platform) {
    SavePlatform.android => FolderRecentFiles(
      () async => [
        ?(await AndroidStorageReader(methods).read())?.downloads,
        ...folders,
      ],
    ),
    SavePlatform.ios ||
    SavePlatform.macos ||
    SavePlatform.windows ||
    SavePlatform.linux ||
    SavePlatform.web ||
    SavePlatform.other => null,
  };
}
