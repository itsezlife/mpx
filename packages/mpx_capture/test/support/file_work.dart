import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// The file work under way, so that a test waits for its end instead of for a
/// time.
///
/// The system does it off the event queue: `pumpEventQueue` does not wait for
/// it, and how long it takes is up to the machine. Every `File` made during the
/// test is one that is counted; [settle] returns once none has work left and
/// the queue is empty.
final class FileWork extends IOOverrides {
  /// Watches the files of the running test. Make it in `setUp`.
  FileWork.watch() {
    final before = IOOverrides.current;
    IOOverrides.global = this;
    addTearDown(() => IOOverrides.global = before);
  }

  final Set<Future<void>> _underWay = {};

  /// Waits until nothing is under way: what the queue holds has run, and so
  /// has every read, write and delete it began, and all that followed.
  Future<void> settle() async {
    await pumpEventQueue();
    while (_underWay.isNotEmpty) {
      await Future.wait(_underWay.toList());
      await pumpEventQueue();
    }
  }

  Future<T> _count<T>(Future<T> work) {
    // The caller hears of a failure; the count only of the end.
    late final Future<void> ended;
    ended = work
        .then<void>((_) {}, onError: (Object _) {})
        .whenComplete(() => _underWay.remove(ended));
    _underWay.add(ended);
    return work;
  }

  @override
  File createFile(String path) => _CountedFile(super.createFile(path), this);
}

/// The calls the package and its fakes make; another one fails the test that
/// makes it.
final class _CountedFile implements File {
  _CountedFile(this._file, this._work);

  final File _file;
  final FileWork _work;

  @override
  String get path => _file.path;

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) => _work
      ._count(_file.open(mode: mode))
      .then((open) => _CountedOpenFile(open, _work));

  @override
  Future<Uint8List> readAsBytes() => _work._count(_file.readAsBytes());

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) =>
      _work._count(_file.delete(recursive: recursive));

  @override
  bool existsSync() => _file.existsSync();

  @override
  RandomAccessFile openSync({FileMode mode = FileMode.read}) =>
      _file.openSync(mode: mode);

  @override
  void deleteSync({bool recursive = false}) =>
      _file.deleteSync(recursive: recursive);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _CountedOpenFile implements RandomAccessFile {
  _CountedOpenFile(this._open, this._work);

  final RandomAccessFile _open;
  final FileWork _work;

  @override
  Future<RandomAccessFile> writeFrom(
    List<int> buffer, [
    int start = 0,
    int? end,
  ]) => _work._count(_open.writeFrom(buffer, start, end));

  @override
  Future<RandomAccessFile> setPosition(int position) =>
      _work._count(_open.setPosition(position));

  @override
  Future<RandomAccessFile> truncate(int length) =>
      _work._count(_open.truncate(length));

  @override
  Future<int> length() => _work._count(_open.length());

  @override
  Future<void> close() => _work._count(_open.close());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
