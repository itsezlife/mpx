import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_library/src/files/combined_file_source.dart';
import 'package:mpx_library/src/files/directory_file_source.dart';
import 'package:mpx_library/src/files/entry_file_source.dart';
import 'package:mpx_library/src/files/file_root.dart';
import 'package:mpx_library/src/files/file_source.dart';
import 'package:mpx_library/src/platform/android_file_source.dart';
import 'package:mpx_library/src/platform/platform_media_library.dart';
import 'package:mpx_library/src/platform/save_platform.dart';
import 'package:mpx_library/src/platform/save_writer_vm.dart'
    if (dart.library.js_interop) 'package:mpx_library/src/platform/save_writer_js.dart'
    as environment_specific;

/// The [FileSource] of the platform the app runs on.
///
/// | Platform | Roots, in order |
/// | --- | --- |
/// | Android | the device's storage, each removable volume, the app's folder when the host names one, the gallery |
/// | iOS | the gallery, the system file picker |
/// | Desktops, web | no source: the host uses the file intake |
///
/// On Android a storage root is walked where the system lets the app read
/// the tree: with all-files access on API 30 and later, and on API 29 and
/// below with the storage read permission and, on 29, the old storage model.
/// Otherwise it opens the system picker. The plugin declares no permission
/// and never asks for all-files access; what the host's manifest declares
/// decides.
///
/// A host's own trees join it in a `CombinedFileSource`.
abstract final class PlatformFileSource {
  /// The plugin's event channel for volumes mounted and removed.
  static const EventChannel eventsChannel = EventChannel(
    'dev.mpx.library/files',
  );

  /// The source of this platform, null where there is none.
  ///
  /// [appFolder] is the absolute path of the folder the app keeps its files
  /// in, a root on Android while it exists; iOS leaves it out, and a host
  /// that wants it there joins a `DirectoryFileSource`.
  static FileSource? create({String? appFolder}) => over(
    platform: environment_specific.$savePlatform(),
    appFolder: appFolder,
  );

  /// The source of [platform], for a test that drives another platform's
  /// rules over its own channels.
  @visibleForTesting
  static FileSource? over({
    required SavePlatform platform,
    String? appFolder,
    MethodChannel methods = PlatformMediaLibrary.methodsChannel,
    EventChannel events = eventsChannel,
  }) => switch (platform) {
    SavePlatform.android => CombinedFileSource([
      AndroidFileSource(methods: methods, events: events),
      if (appFolder != null)
        DirectoryFileSource(
          id: const FileRootId('app'),
          path: appFolder,
          kind: FileRootKind.appFolder,
        ),
      EntryFileSource(const [_gallery]),
    ]),
    SavePlatform.ios => EntryFileSource(const [
      _gallery,
      FileRoot(
        id: FileRootId('system'),
        kind: FileRootKind.systemFiles,
        reach: FileReach.systemPicker(),
      ),
    ]),
    SavePlatform.macos ||
    SavePlatform.windows ||
    SavePlatform.linux ||
    SavePlatform.web ||
    SavePlatform.other => null,
  };

  static const _gallery = FileRoot(
    id: FileRootId('gallery'),
    kind: FileRootKind.gallery,
    reach: FileReach.mediaLibrary(),
  );
}
