import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/motion/frame_loop_writer.dart';

/// The hook behind [FrameLoopWriter.open] where there are files.
Future<FrameLoopWriter> $openFrameLoopWriter(String path, FrameLoop loop) =>
    FrameLoopWriter$VM.open(path, loop);

/// [FrameLoopWriter] on an isolate of its own.
///
/// It writes beside [path] and renames at the end.
final class FrameLoopWriter$VM implements FrameLoopWriter {
  FrameLoopWriter$VM._(this._path, this._answers, this._frames);

  /// Begins the file at [path].
  static Future<FrameLoopWriter$VM> open(String path, FrameLoop loop) async {
    final port = ReceivePort();
    final answers = StreamIterator<Object?>(port);
    try {
      await Isolate.spawn(
        _write,
        (port.sendPort, _partOf(path), loop),
        onError: port.sendPort,
        onExit: port.sendPort,
        debugName: 'frame loop',
      );
      return FrameLoopWriter$VM._(
        path,
        answers,
        _read<SendPort>(await _next(answers)),
      );
    } on Object {
      await answers.cancel();
      rethrow;
    }
  }

  final String _path;
  final StreamIterator<Object?> _answers;
  final SendPort _frames;
  bool _isOver = false;
  bool _hasExited = false;

  static String _partOf(String path) => '$path.part';

  @override
  int get bytes => _bytes;
  int _bytes = 0;

  // The answer that is waited for: a frame may still be on its way when the
  // file is given up.
  Future<void>? _adding;

  @override
  Future<void> add(Uint8List pixels) => _adding = _add(pixels);

  Future<void> _add(Uint8List pixels) async {
    _frames.send(TransferableTypedData.fromList([pixels]));
    _bytes = _read<int>(await _answer());
  }

  @override
  Future<void> close() async {
    _frames.send(true);
    _bytes = _read<int>(await _answer());
    await _exited();
    await File(_partOf(_path)).rename(_path);
    _isOver = true;
  }

  @override
  Future<void> abort() async {
    if (_isOver) return;
    _isOver = true;
    _frames.send(false);
    try {
      await _adding;
    } on Object {
      // Whoever added it was told.
    }
    await _exited();
    try {
      await File(_partOf(_path)).delete();
    } on PathNotFoundException {
      // Gone is what was asked for.
    }
  }

  // Null once it is gone, which it says last.
  static Future<Object?> _next(StreamIterator<Object?> answers) async =>
      await answers.moveNext() ? answers.current : null;

  Future<Object?> _answer() async {
    final answer = _hasExited ? null : await _next(_answers);
    if (answer == null) _hasExited = true;
    return answer;
  }

  // Until then it may still have the file open.
  Future<void> _exited() async {
    while (await _answer() != null) {}
    await _answers.cancel();
  }

  static T _read<T extends Object>(Object? answer) => switch (answer) {
    final T answer => answer,
    _Failure(:final error, :final stackTrace) => Error.throwWithStackTrace(
      error,
      stackTrace,
    ),
    final other => throw StateError('The writer ended: $other'),
  };

  // --- On the isolate ---

  // Answers with its port, then to each frame with the length so far, then to
  // the end with that of the file.
  static Future<void> _write((SendPort, String, FrameLoop) begin) async {
    final (answers, path, loop) = begin;
    final frames = ReceivePort();
    RandomAccessFile? file;
    try {
      final packer = FrameLoopPacker(loop);
      file = File(path).openSync(mode: FileMode.write)
        ..setPositionSync(packer.headLength);
      answers.send(frames.sendPort);
      await for (final message in frames) {
        if (message == false) break;
        if (message == true) {
          file
            ..setPositionSync(0)
            ..writeFromSync(packer.head())
            ..flushSync();
          answers.send(packer.bytes);
          break;
        }
        final pixels = (message! as TransferableTypedData).materialize();
        file.writeFromSync(packer.add(pixels.asUint8List()));
        answers.send(packer.bytes);
      }
    } on Object catch (error, stackTrace) {
      answers.send(_Failure(error, stackTrace));
    } finally {
      file?.closeSync();
      frames.close();
    }
  }
}

final class _Failure {
  const _Failure(this.error, this.stackTrace);

  final Object error;
  final StackTrace stackTrace;
}
