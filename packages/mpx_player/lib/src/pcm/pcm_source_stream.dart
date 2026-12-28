import 'dart:async';
import 'dart:ffi';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:http_bytes_cache/native_reader.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/native/native_player_backend.dart'
    show PlayerSourceWatch;
import 'package:mpx_player/src/pcm/pcm_player.dart';
import 'package:mpx_player/src/pcm/pcm_symbols.dart';

/// Opens the bytes of a source that a player reads while they arrive.
typedef PcmStreamOpener =
    Future<PcmSourceStream> Function(RangedRequest source, CancelToken cancel);

/// A file on its way through the bytes cache, for one player: native code reads
/// what is there, what it misses is fetched, and the player is told once enough
/// of that came.
final class PcmSourceStream {
  PcmSourceStream._(this._publication, this._bytes, this._watch, this._cancel) {
    _events = _publication.resource.events.listen(_changed);
    _failures = _publication.failures.listen(_failed);
    unawaited(_cancel.whenCancel.then((_) => _end(StateError('Cancelled'))));
  }

  /// Opens [source] once the cache knows how long it is; ends with an error
  /// where that fails, or [cancel] fires.
  static Future<PcmSourceStream> open(
    NativeRangedReaders readers,
    RangedRequest source,
    CancelToken cancel, {
    PlayerSourceWatch? watchSource,
  }) async {
    final publication = await readers.publish(source);
    try {
      final resource = publication.resource;
      await resource.ensure(const ByteRange(0, 1), cancelToken: cancel);
      final length = resource.totalLength;
      if (length == null) throw StateError('No length of ${source.cacheKey}');
      final bytes = using((arena) {
        final bytes = arena<PcmBytesStruct>();
        final isOpen = pcmBytesOpen(
          Pointer.fromAddress(NativeRangedReaders.apiAddress),
          source.cacheKey.value.toNativeUtf8(allocator: arena).cast(),
          length,
          bytes,
        );
        if (isOpen == 0) throw StateError('${source.cacheKey} does not open');
        return NativeSoundBytes(
          user: bytes.ref.user.address,
          read: bytes.ref.read.address,
          close: bytes.ref.close.address,
          length: length,
        );
      });
      return PcmSourceStream._(
        publication,
        bytes,
        watchSource?.call(source),
        cancel,
      );
    } on Object {
      await publication.close();
      rethrow;
    }
  }

  final NativePublication _publication;
  final NativeSoundBytes _bytes;
  final AssetOutsideReader? _watch;
  final CancelToken _cancel;
  late final StreamSubscription<RangedEvent> _events;
  late final StreamSubscription<ByteRange> _failures;

  /// Opens the file with the codec's [files], once what that reads is there.
  /// The file is the caller's. Ends with an error where it cannot, also when
  /// this is closed meanwhile.
  Future<NativeSoundFile> openFile(NativeSoundStreams files) async {
    while (true) {
      if (_isClosed) throw StateError('$_key is closed');
      if (_failure case (final error, final stackTrace)?) {
        Error.throwWithStackTrace(error, stackTrace);
      }
      final file = files.openStreamed(_bytes);
      if (file != null) {
        _isOpened = true;
        return file;
      }
      await (_landing = Completer()).future;
    }
  }

  /// Has [player], which plays the opened file, go on as its bytes come.
  /// [onChanged] hears that more is [there], [onFailed] that what the player
  /// waits for does not come.
  void feed(
    PcmPlayer player, {
    required void Function() onChanged,
    required void Function(Object error) onFailed,
  }) {
    _player = player;
    _onChanged = onChanged;
    _onFailed = onFailed;
    // What came since the file was opened was told to nobody.
    if (_failure case (final error, _)?) return _end(error);
    player.landed();
  }

  PcmPlayer? _player;
  void Function()? _onChanged;
  void Function(Object error)? _onFailed;
  bool _isOpened = false;
  bool _isClosed = false;

  /// The parts of the file that are there, each from 0 to 1 of its length.
  List<(double, double)> get there => [
    for (final (start, end) in _publication.resource.ranges.spans)
      (start / _bytes.length, end / _bytes.length),
  ];

  // What the opening waits for, while it does.
  Completer<void>? _landing;

  void _changed(RangedEvent event) {
    if (event is RangesReset) {
      // What the player has read says nothing about it.
      return _end(StateError('$_key became another file'));
    }
    final resource = _publication.resource;
    _watch?.report(resource.ranges.coveredBytes, resource.totalLength);
    _onChanged?.call();
    if (_landing case final landing? when !landing.isCompleted) {
      landing.complete();
    }
    if (_player case final player? when _isEnough(player)) player.landed();
  }

  // Whether the player has a while to play from the byte it misses on: without
  // that a slow connection would give the sound in scraps. Bytes it does not
  // miss, as far as is known here, are always enough: it may have come to one a
  // moment ago.
  bool _isEnough(PcmPlayer player) {
    final missing = _missing;
    if (missing < 0) return true;
    final aWhile = math.min(
      _bytes.length * OggOpusCodec.sampleRate ~/ math.max(player.length, 1),
      _mostWaitedFor,
    );
    return _publication.resource.ranges.covers(
      missing,
      math.min(missing + aWhile, _bytes.length),
    );
  }

  // Less than what the cache's reader fetches at least from a byte that is
  // missed, so that it comes.
  static const int _mostWaitedFor = 256 * 1024;

  int get _missing => pcmBytesMissing(Pointer.fromAddress(_bytes.user));

  // Bytes asked for ahead may fail unheard: they are asked for again where the
  // player comes to them.
  void _failed(ByteRange range) {
    final missing = _missing;
    if (missing < range.start || missing >= range.end!) return;
    final error = StateError('Byte $missing of $_key did not come');
    _end(error);
  }

  // Why it goes no further, kept for whoever comes to ask only then.
  (Object, StackTrace)? _failure;

  // Ends the opening, or tells the player's owner, once.
  void _end(Object error) {
    _failure ??= (error, StackTrace.current);
    if (_landing case final landing? when !landing.isCompleted) {
      landing.completeError(error);
    }
    final onFailed = _onFailed;
    _onFailed = null;
    onFailed?.call(error);
  }

  BytesCacheKey get _key => _publication.resource.key;

  /// Fetches nothing more for the player and lets the bytes go. The opened file
  /// stays its player's to close, after this. Idempotent.
  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    _onFailed = null;
    _onChanged = null;
    _player = null;
    _end(StateError('$_key was closed while it opened'));
    if (!_isOpened) {
      Pointer<NativeFunction<Void Function(Pointer<Void>)>>.fromAddress(
        _bytes.close,
      ).asFunction<void Function(Pointer<Void>)>()(
        Pointer.fromAddress(_bytes.user),
      );
    }
    _publication.stopHints();
    await _events.cancel();
    await _failures.cancel();
    _watch?.close();
    await _publication.close();
  }
}
