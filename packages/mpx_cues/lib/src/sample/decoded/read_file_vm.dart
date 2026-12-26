import 'dart:io';
import 'dart:typed_data';

/// The bytes of the file at [path], or null when it is larger than [largest].
Future<Uint8List?> $readFile(String path, {required int largest}) async {
  final file = File(path);
  return await file.length() > largest ? null : await file.readAsBytes();
}
