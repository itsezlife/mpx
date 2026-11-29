import 'package:mpx_library/src/open/file_opener.dart';

/// A [FileOpener] for tests: records every call and answers [result].
final class FakeFileOpener implements FileOpener {
  /// An opener that opens everything and can reveal.
  FakeFileOpener({this.canReveal = true});

  @override
  bool canReveal;

  /// What every call answers from now on.
  FileOpenResult result = FileOpenResult.opened;

  /// Every [open] call, oldest first.
  final List<({String path, String name, String mimeType})> opens = [];

  /// Every [reveal] call's path, oldest first.
  final List<String> reveals = [];

  @override
  Future<FileOpenResult> open(
    String path, {
    required String name,
    required String mimeType,
  }) async {
    opens.add((path: path, name: name, mimeType: mimeType));
    return result;
  }

  @override
  Future<FileOpenResult> reveal(String path) async {
    reveals.add(path);
    return canReveal ? result : FileOpenResult.unavailable;
  }
}
