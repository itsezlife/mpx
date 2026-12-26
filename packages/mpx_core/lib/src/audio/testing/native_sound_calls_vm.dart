import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:mpx_core/src/audio/native_sound_file.dart';
import 'package:mpx_core/src/audio/testing/native_sound_calls.dart';

/// Makes the bytes over functions of this isolate.
ArrivingSoundBytes $createArrivingSoundBytes(Uint8List file) =>
    ArrivingSoundBytes$VM(file);

/// Calls the addresses of [file].
CalledSoundFile $callSoundFile(NativeSoundFile file) =>
    CalledSoundFile$VM(file);

/// The [ArrivingSoundBytes] of the platforms with native code.
final class ArrivingSoundBytes$VM implements ArrivingSoundBytes {
  /// Creates the bytes of [_file].
  ArrivingSoundBytes$VM(this._file);

  final Uint8List _file;
  late final List<bool> _isHere = List.filled(_file.length, false);

  @override
  final List<int> missed = [];

  @override
  int read = 0;

  @override
  int answer = NativeSoundBytes.waits;

  @override
  bool isClosed = false;

  late final NativeCallable<
    Int64 Function(Pointer<Void>, Int64, Pointer<Uint8>, Int64)
  >
  _read = NativeCallable.isolateLocal(_onRead, exceptionalReturn: -1);
  late final NativeCallable<Void Function(Pointer<Void>)> _close =
      NativeCallable.isolateLocal((Pointer<Void> _) => isClosed = true);

  @override
  NativeSoundBytes get bytes => NativeSoundBytes(
    user: 0,
    read: _read.nativeFunction.address,
    close: _close.nativeFunction.address,
    length: _file.length,
  );

  @override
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

  @override
  void dispose() {
    _read.close();
    _close.close();
  }
}

/// The [CalledSoundFile] of the platforms with native code.
final class CalledSoundFile$VM implements CalledSoundFile {
  /// Calls [file].
  CalledSoundFile$VM(this.file);

  @override
  final NativeSoundFile file;

  Pointer<Void> get _user => Pointer.fromAddress(file.user);

  @override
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

  @override
  int seek(int position) =>
      Pointer<NativeFunction<Int32 Function(Pointer<Void>, Int64)>>.fromAddress(
        file.seek,
      ).asFunction<int Function(Pointer<Void>, int)>()(_user, position);

  @override
  void close() =>
      Pointer<NativeFunction<Void Function(Pointer<Void>)>>.fromAddress(
        file.close,
      ).asFunction<void Function(Pointer<Void>)>()(_user);

  @override
  Float32List readAll() {
    final all = <double>[];
    while (true) {
      final next = read(4800)!;
      if (next.isEmpty) return Float32List.fromList(all);
      all.addAll(next);
    }
  }
}
