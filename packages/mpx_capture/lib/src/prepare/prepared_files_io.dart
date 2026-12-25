import 'dart:io';

/// The size of the file at [path]; 0 when there is none.
Future<int> $lengthOf(String path) async {
  final file = File(path);
  return file.existsSync() ? file.length() : 0;
}

/// Deletes the file at [path] when there is one.
void $delete(String path) {
  final file = File(path);
  if (file.existsSync()) file.deleteSync();
}

/// Writes [bytes] to [path] (replaced); true when written.
bool $write(String path, List<int> bytes) {
  File(path).writeAsBytesSync(bytes);
  return true;
}

/// Makes the folder at [path] and its parents when they are not there.
Future<void> $ensureDirectory(String path) async {
  await Directory(path).create(recursive: true);
}

/// Whether there is a file at [path].
bool $exists(String path) => File(path).existsSync();
