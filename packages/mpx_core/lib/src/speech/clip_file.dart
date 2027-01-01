import 'dart:typed_data';

/// The file of a clip, lent to whoever reads its sound until [release].
final class ClipFile {
  /// Lends a file. [path] is where it is, [read] gives its bytes and
  /// [onRelease] runs once, on the first [release].
  ClipFile({
    required Future<Uint8List> Function() read,
    this.path,
    Future<void> Function()? onRelease,
  }) : _read = read,
       _onRelease = onRelease;

  /// A file that is only [bytes].
  ClipFile.bytes(Uint8List bytes) : this(read: () async => bytes);

  final Future<Uint8List> Function() _read;
  final Future<void> Function()? _onRelease;
  bool _released = false;

  /// The absolute path, or an object URL on the web; null where there is no
  /// file, only its bytes.
  final String? path;

  /// The whole file. For a reader that cannot work from [path], since it holds
  /// all of it in memory.
  Future<Uint8List> read() => _read();

  /// Whether [release] already ran.
  bool get isReleased => _released;

  /// Gives the file back. Idempotent.
  Future<void> release() async {
    if (_released) return;
    _released = true;
    await _onRelease?.call();
  }

  // The path can name the user's file: it goes into no log.
  @override
  String toString() => 'ClipFile(released: $_released)';
}
