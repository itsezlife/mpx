import 'package:mpx_editor/src/session/edit_files.dart';

/// The web hook behind [EditFiles.directory]: a browser has no directories.
EditFiles $createEditFiles(String path) => throw UnsupportedError(
  'There are no directories in a browser: use EditFiles.memory.',
);
