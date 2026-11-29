import 'package:mpx_library/src/open/file_opener.dart';
import 'package:mpx_library/src/platform/desktop_file_opener.dart';
import 'package:mpx_library/src/platform/desktop_save_writer.dart'
    show DesktopPlatform;
import 'package:mpx_library/src/platform/no_adapter_file_opener.dart';
import 'package:mpx_library/src/platform/save_platform.dart';

/// The Dart opener of [platform] on a native process: Windows and Linux
/// start the system's commands ([DesktopFileOpener]); any other platform
/// that reaches here has none.
FileOpener $createFileOpener(SavePlatform platform) => switch (platform) {
  SavePlatform.windows => DesktopFileOpener(DesktopPlatform.windows),
  SavePlatform.linux => DesktopFileOpener(DesktopPlatform.linux),
  _ => NoAdapterFileOpener(platform.name),
};
