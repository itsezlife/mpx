import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/clip/clip_sound_symbols.dart';
import 'package:mpx_player/src/clip/mp4_sound_track.dart';
import 'package:mpx_player/src/clip/platform_clip_sounds.dart';

/// Those of this device.
PlatformClipSounds $platformClipSounds() => PlatformClipSounds$VM();

/// The [PlatformClipSounds] over the package's native side.
final class PlatformClipSounds$VM implements PlatformClipSounds {
  /// What the files of a type are named, for a system that goes by the name.
  static const Map<String, String> _names = {
    'video/mp4': 'mp4',
    'video/quicktime': 'mov',
    'audio/mp4': 'm4a',
    'audio/m4a': 'm4a',
    'audio/x-m4a': 'm4a',
    'audio/mpeg': 'mp3',
    'audio/mp3': 'mp3',
    'audio/flac': 'flac',
    'audio/x-flac': 'flac',
    'audio/wav': 'wav',
    'audio/x-wav': 'wav',
  };

  static final bool _isAvailable = () {
    // No decoder there, and so no library.
    if (Platform.isLinux) return false;
    try {
      return clipSoundIsAvailable() != 0;
      // The one sign of a target no library was bundled for.
      // ignore: avoid_catching_errors
    } on ArgumentError {
      return false;
    }
  }();

  @override
  bool supports(String mimeType) =>
      _isAvailable && _names.containsKey(mimeType.toLowerCase());

  @override
  Future<ClipSound> open(ClipFile file, {required String mimeType}) async {
    if (!supports(mimeType)) {
      throw const ClipSoundFailed(ClipSoundFailed.unsupported);
    }
    final type = mimeType.toLowerCase();
    final _NamedFile named;
    try {
      named = await _NamedFile.of(file, extension: _names[type]!);
    } on Object catch (error) {
      throw ClipSoundFailed(ClipSoundFailed.unreadable, cause: error);
    }
    final _Opened opened;
    try {
      opened = await _openAway(named.path, type);
    } on Object {
      await named.release();
      rethrow;
    }
    return _PlatformClipSound(opened, named);
  }
}

/// A file whose name says what it is. Apple's systems go by the name, and the
/// file of a cache has none that helps.
final class _NamedFile {
  const _NamedFile(this.path, [this._folder]);

  static Future<_NamedFile> of(
    ClipFile file, {
    required String extension,
  }) async {
    final path = file.path;
    final goesByName = Platform.isIOS || Platform.isMacOS;
    if (path != null &&
        (!goesByName || path.toLowerCase().endsWith('.$extension'))) {
      return _NamedFile(path);
    }
    final folder = await Directory.systemTemp.createTemp('mpx_clip_sound_');
    final named = _NamedFile('${folder.path}/sound.$extension', folder);
    try {
      if (path == null) {
        await File(named.path).writeAsBytes(await file.read());
      } else {
        await Link(named.path).create(path);
      }
    } on Object {
      await named.release();
      rethrow;
    }
    return named;
  }

  final String path;
  final Directory? _folder;

  Future<void> release() async {
    try {
      await _folder?.delete(recursive: true);
    } on FileSystemException {
      // The system empties its temporary folder itself.
    }
  }
}

typedef _Opened = ({int address, int sampleRate, int channels, int duration});

// What leaves the isolate is static and takes only numbers and texts, so that
// nothing else goes along with it.

Future<_Opened> _openAway(String path, String mimeType) =>
    Isolate.run(() => _open(path, mimeType), debugName: 'mpx_player clip open');

Future<Float32List> _readAway(int address, int count, int channels) =>
    Isolate.run(
      () => _read(address, count, channels),
      debugName: 'mpx_player clip read',
    );

Future<void> _closeAway(int address) => Isolate.run(
  () => clipSoundClose(Pointer.fromAddress(address)),
  debugName: 'mpx_player clip close',
);

_Opened _open(String path, String mimeType) => using((arena) {
  final info = arena<ClipSoundInfoStruct>();
  final goesByEdits = Platform.isIOS || Platform.isMacOS;
  final track = goesByEdits ? null : _trackOf(path);
  final sound = clipSoundOpen(
    _text(path, arena),
    _text(mimeType, arena),
    track?.start.inMicroseconds ?? 0,
    track?.before.inMicroseconds ?? 0,
    info,
  );
  final ClipSoundInfoStruct(:error, :detail) = info.ref;
  if (sound == nullptr) throw _failure(error, detail);
  return (
    address: sound.address,
    sampleRate: info.ref.sampleRate,
    channels: info.ref.channels,
    duration: info.ref.duration,
  );
});

/// What the MP4 at [path] says of its sound, out of the one box that does; null
/// for another file.
Mp4SoundTrack? _trackOf(String path) {
  try {
    final file = File(path).openSync();
    try {
      final length = file.lengthSync();
      var at = 0;
      while (length - at >= 16) {
        file.setPositionSync(at);
        final head = ByteData.sublistView(file.readSync(16));
        final size = switch (head.getUint32(0)) {
          0 => length - at,
          1 => head.getUint64(8),
          final size => size,
        };
        if (size < 8 || size > length - at) break;
        // `moov`.
        if (head.getUint32(4) == 0x6D6F6F76) {
          file.setPositionSync(at);
          return Mp4SoundTrack.of(file.readSync(size));
        }
        at += size;
      }
    } finally {
      file.closeSync();
    }
  } on FileSystemException {
    // The decoder says what is wrong with the file.
  }
  return null;
}

Float32List _read(int address, int count, int channels) => using((arena) {
  final samples = arena<Float>(count * channels);
  final sound = Pointer<ClipSoundHandle>.fromAddress(address);
  final read = clipSoundRead(sound, samples, count);
  if (read < 0) throw _failure(read, clipSoundDetail(sound));
  return Float32List.fromList(samples.asTypedList(read * channels));
});

Pointer<Uint8> _text(String text, Allocator allocator) {
  final units = utf8.encode(text);
  final copy = allocator<Uint8>(units.length + 1);
  copy.asTypedList(units.length + 1)
    ..setAll(0, units)
    ..[units.length] = 0;
  return copy;
}

ClipSoundFailed _failure(int number, int detail) =>
    ClipSoundFailed(switch (number) {
      ClipSoundNumber.unsupported => ClipSoundFailed.unsupported,
      ClipSoundNumber.noSound => ClipSoundFailed.noSound,
      _ => ClipSoundFailed.unreadable,
    }, cause: detail);

/// Calls go to the native side one after another.
final class _PlatformClipSound implements ClipSound, Finalizable {
  _PlatformClipSound(_Opened opened, this._file)
    : _sound = Pointer.fromAddress(opened.address),
      sampleRate = opened.sampleRate,
      channels = opened.channels,
      duration = opened.duration < 0
          ? null
          : Duration(microseconds: opened.duration) {
    _finalizer.attach(this, _sound, detach: this);
  }

  static final NativeFinalizer _finalizer = NativeFinalizer(
    Native.addressOf(clipSoundClose),
  );

  final Pointer<Void> _sound;
  final _NamedFile _file;

  @override
  final int sampleRate;

  @override
  final int channels;

  @override
  final Duration? duration;

  Future<void> _last = Future.value();
  Future<void>? _closing;

  Future<T> _serve<T>(Future<T> Function() call) {
    final served = _last.then((_) => call());
    // The caller gets the error; the next call does not depend on it.
    _last = served.then<void>((_) {}, onError: (_) {});
    return served;
  }

  @override
  Future<Float32List> read(int count) async {
    RangeError.checkValueInInterval(count, 1, 1 << 30, 'count');
    if (_closing != null) throw StateError('The sound is closed.');
    final most = math.min(count, sampleRate);
    return _serve(() => _readAway(_sound.address, most, channels));
  }

  @override
  Future<void> close() => _closing ??= _serve(() async {
    _finalizer.detach(this);
    await _closeAway(_sound.address);
    await _file.release();
  });
}
