import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_video_decoder/src/animation/ffi/mpx_animation_symbols.dart';
import 'package:mpx_video_decoder/src/animation/quality_search.dart';
import 'package:mpx_video_decoder/src/animation/webm_writer.dart';

/// The hook behind `SoftwareAnimationEncoder.isAvailable`: whether the library
/// is in the app and speaks the version these bindings do.
bool $hasAnimationEncoder() {
  try {
    return mpxAnimationAbiVersion() == MpxAnimationAbi.expectedVersion;
    // A library that is not there surfaces as exactly this Error: it is the
    // answer asked for, not a bug to propagate.
    // ignore: avoid_catching_errors
  } on ArgumentError {
    return false;
  }
}

/// The hook behind `SoftwareAnimationEncoder.encodeAnimation`.
Future<EncodedAnimation> $encodeAnimation(
  String loopPath, {
  required AnimationSpec spec,
  required String outputPath,
  ValueChanged<double>? onProgress,
  CancellationToken? cancellation,
}) async {
  final answers = ReceivePort();
  SendPort? commands;
  var isCancelled = false;
  final forget = cancellation?.onCancel(() {
    isCancelled = true;
    commands?.send(null);
  });
  try {
    await Isolate.spawn(
      _AnimationWorker.run,
      (answers.sendPort, loopPath, spec, outputPath),
      onError: answers.sendPort,
      onExit: answers.sendPort,
      debugName: 'animation encoder',
    );
    await for (final answer in answers) {
      switch (answer) {
        case final SendPort port:
          commands = port;
          if (isCancelled) port.send(null);
        case final double fraction:
          if (!isCancelled) onProgress?.call(fraction);
        case final EncodedAnimation encoded:
          return encoded;
        case _Failure(:final error, :final stackTrace):
          Error.throwWithStackTrace(error, stackTrace);
        case final other:
          throw AnimationEncodeFailed(
            AnimationEncodeFailed.encoder,
            cause: 'The isolate ended: $other',
          );
      }
    }
    throw const AnimationEncodeFailed(AnimationEncodeFailed.encoder);
  } finally {
    forget?.call();
    answers.close();
  }
}

final class _Failure {
  const _Failure(this.error, this.stackTrace);

  final AnimationEncodeFailed error;
  final StackTrace stackTrace;
}

/// One encode, on its isolate. It holds one frame at a time, whatever the
/// length: each pass reads the loop again.
final class _AnimationWorker {
  _AnimationWorker(this._answers, this._loop, this._spec);

  final SendPort _answers;
  final _LoopReader _loop;
  final AnimationSpec _spec;
  bool _isCancelled = false;

  // The bytes of each frame in the last attempt that ran to its end.
  List<int>? _sizes;

  // The part of the work the first pass is; the rest is shared by the attempts.
  static const double _lookShare = 0.1;

  static Future<void> run(
    (SendPort, String, AnimationSpec, String) begin,
  ) async {
    final (answers, loopPath, spec, outputPath) = begin;
    final commands = ReceivePort();
    _LoopReader? loop;
    try {
      loop = _LoopReader.open(loopPath);
      final worker = _AnimationWorker(answers, loop, spec);
      commands.listen((_) => worker._isCancelled = true);
      answers.send(commands.sendPort);
      final file = await worker._encode();
      _write(file, outputPath);
      answers
        ..send(1.0)
        ..send(
          EncodedAnimation(
            format: AnimationFormat.webm,
            size: loop.loop.size,
            duration: spec.duration,
            frameRate: spec.frameRate,
            byteSize: file.length,
          ),
        );
    } on AnimationEncodeFailed catch (error, stackTrace) {
      answers.send(_Failure(error, stackTrace));
    } on Object catch (error, stackTrace) {
      answers.send(
        _Failure(
          // As text: not every error can leave its isolate.
          AnimationEncodeFailed(AnimationEncodeFailed.encoder, cause: '$error'),
          stackTrace,
        ),
      );
    } finally {
      loop?.close();
      commands.close();
    }
  }

  static void _write(Uint8List bytes, String path) {
    final part = File('$path.part');
    try {
      part
        ..writeAsBytesSync(bytes, flush: true)
        ..renameSync(path);
    } on FileSystemException catch (error, stackTrace) {
      if (part.existsSync()) part.deleteSync();
      Error.throwWithStackTrace(
        AnimationEncodeFailed(
          AnimationEncodeFailed.unwritable,
          cause: '$error',
        ),
        stackTrace,
      );
    }
  }

  Future<Uint8List> _encode() async {
    final FrameLoop(:size, :bytesPerFrame) = _loop.loop;
    if (math.max(size.width, size.height) > MpxAnimationAbi.maxEdge ||
        _spec.length > MpxAnimationAbi.maxFrames) {
      throw const AnimationEncodeFailed(AnimationEncodeFailed.unsupported);
    }
    final out = calloc<Pointer<Void>>();
    final pixels = calloc<Uint8>(bytesPerFrame);
    try {
      _check(
        mpxAnimationOpen(
          size.width,
          size.height,
          _spec.frameRate,
          _spec.length,
          // More make the files no smaller and were no faster at this size.
          Platform.numberOfProcessors.clamp(1, 4),
          out,
        ),
      );
      return await _search(out.value, pixels);
    } finally {
      mpxAnimationFree(out.value);
      calloc
        ..free(pixels)
        ..free(out);
    }
  }

  Future<Uint8List> _search(
    Pointer<Void> encoder,
    Pointer<Uint8> pixels,
  ) async {
    await _pass(encoder, pixels, MpxAnimationAbi.look);
    final search = QualitySearch(_spec.maxBytes);
    Uint8List? best;
    for (var next = search.next; next != null; next = search.next) {
      final estimate = await _pass(
        encoder,
        pixels,
        next,
        attempt: search.attempts,
      );
      if (estimate != null) {
        search.tried(next, estimate);
        continue;
      }
      final frames = _frames(encoder);
      _sizes = [
        for (final frame in frames) frame.colour.length + frame.alpha.length,
      ];
      final file = WebmWriter.write(
        frames,
        size: _loop.loop.size,
        frameRate: _spec.frameRate,
        duration: _spec.duration,
      );
      search.tried(next, file.length);
      if (search.best == next) best = file;
    }
    return best ??
        (throw const AnimationEncodeFailed(AnimationEncodeFailed.tooLarge));
  }

  // Null when it ran to its end; or the bytes there would be about, when it was
  // given up because there were too many.
  Future<int?> _pass(
    Pointer<Void> encoder,
    Pointer<Uint8> pixels,
    int quality, {
    int attempt = 0,
  }) async {
    final limit = quality == MpxAnimationAbi.look ? null : _spec.maxBytes;
    final frames = _spec.length;
    _check(mpxAnimationBegin(encoder, quality));
    for (var index = 0; index < frames; index++) {
      // Lets the word that it is cancelled in.
      await Future<void>.delayed(Duration.zero);
      if (_isCancelled) {
        throw const AnimationEncodeFailed(AnimationEncodeFailed.cancelled);
      }
      pixels
          .asTypedList(_loop.loop.bytesPerFrame)
          .setAll(0, _loop.at(_spec.timeOf(index)));
      _check(mpxAnimationAdd(encoder, pixels));
      final bytes = mpxAnimationBytes(encoder);
      if (limit != null && bytes > limit) {
        return math.max(limit + 1, _whole(bytes, mpxAnimationReady(encoder)));
      }
      final passed = (index + 1) / frames;
      _answers.send(
        quality == MpxAnimationAbi.look
            ? passed * _lookShare
            : _lookShare +
                  (1 - _lookShare) *
                      (attempt + passed) /
                      QualitySearch.maxAttempts,
      );
    }
    _check(mpxAnimationEnd(encoder));
    return null;
  }

  // The bytes all frames come to when the first [ready] took [bytes]: as they
  // were spread in the last attempt, for a scene is seldom even.
  int _whole(int bytes, int ready) {
    if (ready == 0) return bytes;
    int sum(Iterable<int> sizes) => sizes.fold(0, (sum, size) => sum + size);
    final share = switch (_sizes) {
      final sizes? => sum(sizes.take(ready)) / sum(sizes),
      null => ready / _spec.length,
    };
    return bytes ~/ share;
  }

  List<WebmFrame> _frames(Pointer<Void> encoder) => using((arena) {
    final data = arena<Pointer<Uint8>>();
    final size = arena<Size>();
    final isKey = arena<Uint32>();
    (Uint8List, bool) packet(int frame, int alpha) {
      _check(mpxAnimationPacket(encoder, frame, alpha, data, size, isKey));
      return (
        Uint8List.fromList(data.value.asTypedList(size.value)),
        isKey.value != 0,
      );
    }

    return [
      for (var frame = 0; frame < _spec.length; frame++)
        if ((packet(frame, 0), packet(frame, 1)) case (
          (final colour, final isKey),
          (final alpha, final isAlphaKey),
        ))
          // A reader begins at a key frame, and both have to be one for that.
          (colour: colour, alpha: alpha, isKey: isKey && isAlphaKey),
    ];
  });

  static void _check(int status) {
    if (status == MpxAnimationAbi.ok) return;
    throw AnimationEncodeFailed(
      AnimationEncodeFailed.encoder,
      cause: 'mpx_animation status $status',
    );
  }
}

/// The frames of a loop's file, one at a time.
final class _LoopReader {
  _LoopReader._(this._file, this._index);

  factory _LoopReader.open(String path) => _reading(() {
    final file = File(path).openSync();
    try {
      final start = file.readSync(FrameLoopIndex.fixedHeadBytes);
      final headBytes = FrameLoopIndex.headBytesOf(start);
      file.setPositionSync(0);
      return _LoopReader._(
        file,
        FrameLoopIndex.read(
          file.readSync(headBytes),
          length: file.lengthSync(),
        ),
      );
    } on Object {
      file.closeSync();
      rethrow;
    }
  });

  final RandomAccessFile _file;
  final FrameLoopIndex _index;

  FrameLoop get loop => _index.loop;

  /// The pixels shown at [time].
  Uint8List at(Duration time) => _reading(() {
    final (:start, :end) = _index.placeOf(loop.frameAt(time));
    _file.setPositionSync(start);
    return _index.unpack(_file.readSync(end - start));
  });

  void close() => _file.closeSync();

  static T _reading<T>(T Function() read) {
    try {
      return read();
    } on Exception catch (error, stackTrace) {
      // A FormatException or a FileSystemException.
      Error.throwWithStackTrace(
        AnimationEncodeFailed(
          AnimationEncodeFailed.unreadableLoop,
          cause: '$error',
        ),
        stackTrace,
      );
    }
  }
}
