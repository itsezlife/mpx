import 'package:mpx_library/src/open/file_opener.dart';
import 'package:mpx_library/src/platform/no_adapter_file_opener.dart';
import 'package:mpx_library/src/platform/save_platform.dart';

/// The opener of a web build: a browser opens no local file.
FileOpener $createFileOpener(SavePlatform platform) =>
    NoAdapterFileOpener(platform.name);
