import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:mpx_core/mpx_core.dart';

/// A file whose bytes come when a test says so, in any order, or never. Read on
/// the isolate that made it.
final class ArrivingFile {
  ArrivingFile(this._file);

  final Uint8List _file;
  late final List<bool> _isHere = List.filled(_file.length, false);

  /// The offsets that were read before their byte was there, in order.
  final List<int> missed = [];

  /// The bytes asked of it, present or not: a reader that holds the whole file
  /// asks for all of them.
  int read = 0;

  /// What a missing byte is answered with: that it is on its way, or a failure.
  int answer = NativeSoundBytes.waits;

  bool isClosed = false;

  late final NativeCallable<
    Int64 Function(Pointer<Void>, Int64, Pointer<Uint8>, Int64)
  >
  _read = NativeCallable.isolateLocal(_onRead, exceptionalReturn: -1);
  late final NativeCallable<Void Function(Pointer<Void>)> _close =
      NativeCallable.isolateLocal((Pointer<Void> _) => isClosed = true);

  NativeSoundBytes get bytes => NativeSoundBytes(
    user: 0,
    read: _read.nativeFunction.address,
    close: _close.nativeFunction.address,
    length: _file.length,
  );

  /// The bytes from [start] up to [end] are there from now on.
  void land(int start, [int? end]) => _isHere.fillRange(
    math.max(start, 0),
    math.min(end ?? _file.length, _file.length),
    true,
  );

  int _onRead(Pointer<Void> _, int offset, Pointer<Uint8> to, int count) {
    if (offset >= _file.length) return 0;
    if (!_isHere[offset]) {
      missed.add(offset);
      return answer;
    }
    var end = offset;
    while (end < math.min(offset + count, _file.length) && _isHere[end]) {
      to[end - offset] = _file[end++];
    }
    read += end - offset;
    return end - offset;
  }

  void dispose() {
    _read.close();
    _close.close();
  }
}

/// A [NativeSoundFile] as a player calls it.
final class CalledFile {
  CalledFile(this.file);

  final NativeSoundFile file;

  Pointer<Void> get _user => Pointer.fromAddress(file.user);

  /// The next samples, up to [count] of each channel; null while it waits.
  Float32List? read(int count) => using((arena) {
    final out = arena<Float>(count * file.channels);
    final got =
        Pointer<
              NativeFunction<
                Int64 Function(Pointer<Void>, Pointer<Float>, Int64)
              >
            >.fromAddress(file.read)
            .asFunction<int Function(Pointer<Void>, Pointer<Float>, int)>()(
          _user,
          out,
          count,
        );
    if (got == NativeSoundBytes.waits) return null;
    if (got < 0) throw StateError('cannot be read: $got');
    return Float32List.fromList(out.asTypedList(got * file.channels));
  });

  /// What the seek answered.
  int seek(int position) =>
      Pointer<NativeFunction<Int32 Function(Pointer<Void>, Int64)>>.fromAddress(
        file.seek,
      ).asFunction<int Function(Pointer<Void>, int)>()(_user, position);

  void close() =>
      Pointer<NativeFunction<Void Function(Pointer<Void>)>>.fromAddress(
        file.close,
      ).asFunction<void Function(Pointer<Void>)>()(_user);

  /// Everything from here to the end; nothing may be missing.
  Float32List readAll() {
    final all = <double>[];
    while (true) {
      final next = read(4800)!;
      if (next.isEmpty) return Float32List.fromList(all);
      all.addAll(next);
    }
  }
}
