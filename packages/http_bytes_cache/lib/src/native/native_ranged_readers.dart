import 'dart:async';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:cancel_token/cancel_token.dart';
import 'package:ffi/ffi.dart';
import 'package:http_bytes_cache/src/bytes_cache.dart';
import 'package:http_bytes_cache/src/bytes_diagnostics.dart';
import 'package:http_bytes_cache/src/http/byte_range.dart';
import 'package:http_bytes_cache/src/http/http_bytes_client.dart';
import 'package:http_bytes_cache/src/http/request_priority.dart';
import 'package:http_bytes_cache/src/native/hbc_bindings.dart';
import 'package:http_bytes_cache/src/ranged/ranged_bytes.dart';

/// The Dart side of the native reader: publishes ranged resources to it,
/// fetches what its readers miss, and signals every landing over FFI.
///
/// Native players open a reader by cache key ([BytesCacheKey.value]) through
/// the C interface in `native/include/http_bytes_cache.h` (or the function
/// table at [apiAddress]). A read of present bytes reads the sparse file
/// directly; a read of missing bytes calls back here, which fetches at least
/// [readAheadBytes] from there at the reader's priority through
/// [RangedResource.ensure], while the reader blocks on its own thread until
/// the "range landed" signal wakes it. Only control messages cross into Dart.
///
/// One per process: the native side has a single fetch callback, so it
/// lets one instance attach at a time, from whichever isolate. An instance
/// whose isolate group ends without [close] (a hot restart) is detached as
/// the group shuts down, and its publications are withdrawn, so the next
/// instance starts from a clean native side. Requires the code asset the
/// package's build hook compiles ([isAvailable]); VM only.
final class NativeRangedReaders implements Finalizable {
  /// Serves readers of [ranged]'s resources.
  ///
  /// Throws [StateError] while another instance is attached in this process
  /// (in any isolate), and [UnsupportedError] when the native library is
  /// missing.
  NativeRangedReaders(this.ranged, {this.readAheadBytes = 512 * 1024}) {
    if (!isAvailable) {
      throw UnsupportedError(
        'The native reader of http_bytes_cache is not built for this target.',
      );
    }
    final fetch = NativeCallable<HbcFetchNative>.listener(_onFetch);
    final owner = hbcAttach(fetch.nativeFunction);
    if (owner == hbcErrBusy) {
      fetch.close();
      throw StateError(
        'Another NativeRangedReaders is attached in this process; close it '
        'first (the native reader has one fetch callback per process).',
      );
    }
    _fetch = fetch;
    _owner = owner;
    _detacher.attach(this, Pointer<Void>.fromAddress(owner), detach: this);
  }

  /// Detaches an instance its isolate group dropped without [close]: native
  /// finalizers run when the group shuts down, which a hot restart does.
  /// [_fetch] keeps the instance reachable until [close], so the finalizer
  /// never runs earlier.
  static final NativeFinalizer _detacher = NativeFinalizer(
    Native.addressOf<NativeFunction<Void Function(Pointer<Void>)>>(
      hbcDetachFinalizer,
    ).cast(),
  );

  /// Whether the native library is loaded and speaks this interface.
  static bool get isAvailable {
    try {
      return hbcAbiVersion() == abiVersion;
    } on Object {
      // No code asset for this target (web builds never get here: this
      // library is VM only).
      return false;
    }
  }

  /// The C interface version this Dart side speaks (`HBC_ABI_VERSION`).
  static const int abiVersion = 3;

  /// Address of the native `hbc_api` function table, for a player's native
  /// code (Kotlin through JNI, Swift) to call the reader functions without
  /// linking this library by name.
  static int get apiAddress => hbcGetApi().address;

  /// The resources served.
  final RangedBytes ranged;

  /// Bytes fetched from a missing offset at least, so a reader moving
  /// forward finds the next bytes landed.
  final int readAheadBytes;

  late final NativeCallable<HbcFetchNative> _fetch;
  late final int _owner;

  /// Publications by native id. Publishing a key twice yields one id (the
  /// native side counts the publications), so an id may hold several.
  final Map<int, Set<NativePublication>> _byId = {};
  var _closed = false;

  /// Opens [request]'s ranged resource and makes it readable natively under
  /// its cache key. Close the publication to withdraw it: blocked readers
  /// then return `HBC_ERR_CLOSED`.
  Future<NativePublication> publish(RangedRequest request) async {
    if (_closed) throw StateError('NativeRangedReaders is closed');
    final resource = await ranged.open(request);
    final id = using((arena) {
      return hbcPublish(
        request.cacheKey.value.toNativeUtf8(allocator: arena).cast(),
        resource.path.toNativeUtf8(allocator: arena).cast(),
        resource.totalLength ?? -1,
      );
    });
    if (id == 0) {
      await resource.close();
      throw StateError(
        'The native reader could not publish ${request.cacheKey}',
      );
    }
    final publication = NativePublication._(this, id, resource);
    (_byId[id] ??= {}).add(publication);
    publication._start();
    return publication;
  }

  /// `HBC_FETCH_HINT`: no read waits on the fetch.
  static const int _hint = 0x100;

  void _onFetch(int id, int offset, int length, int priority) {
    final publications = _byId[id];
    final publication = publications?.firstOrNull;
    if (publication == null) return;
    final end = offset + (length > readAheadBytes ? length : readAheadBytes);
    final level =
        RequestPriority.values[(priority & ~_hint).clamp(
          0,
          RequestPriority.values.length - 1,
        )];
    // A hint is asked on behalf of every publication of the key, and stops
    // when each of them has stopped its hints ([NativePublication.stopHints]).
    final hint = priority & _hint != 0;
    final cancel = hint ? CancelToken() : null;
    if (cancel != null) {
      for (final each in publications!) {
        each._hints.add(cancel);
      }
    }
    // A reader reads forward as the media plays: one part at a time, none
    // planned ahead of it to be thrown away when it leaves the screen.
    publication.resource
        .ensure(
          ByteRange(offset, end),
          priority: PriorityToken(level),
          cancelToken: cancel,
          streaming: true,
        )
        .then(
          (_) {
            for (final each in publications ?? const <NativePublication>{}) {
              each._hints.remove(cancel);
            }
            publication._pushLength();
          },
          onError: (Object error, StackTrace stackTrace) {
            for (final each in publications ?? const <NativePublication>{}) {
              each._hints.remove(cancel);
            }
            if (publication._closed) return;
            // A hint its readers stopped is not a failed fetch.
            if (error is HttpBytesException$Cancelled && hint) return;
            hbcFetchFailed(id, offset, end - offset);
            for (final each in publications ?? const <NativePublication>{}) {
              if (!each._closed) each._failures.add(ByteRange(offset, end));
            }
            BytesDiagnostics.current.report(
              BytesLogEvent(
                level: BytesLogLevel.warning,
                message:
                    'native reader: fetch of ${publication.resource.key} at '
                    '$offset failed: $error',
                op: BytesLogOp.nativeFetch,
                stackTrace: stackTrace,
              ),
            );
          },
        );
  }

  /// Withdraws every publication and detaches from the native side, so
  /// another instance may attach.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    // Detaching first stops native misses from calling back and wakes
    // blocked readers as closed; the publications then only close their
    // handles (their unpublish finds nothing left).
    hbcDetach(_owner);
    _detacher.detach(this);
    for (final publication in [for (final set in _byId.values) ...set]) {
      await publication.close();
    }
    _fetch.close();
  }
}

/// One ranged resource readable natively ([NativeRangedReaders.publish]).
final class NativePublication {
  NativePublication._(this._owner, this.id, this.resource);

  final NativeRangedReaders _owner;

  /// The native resource id.
  final int id;

  /// The shared ranged resource behind it.
  final RangedResource resource;

  StreamSubscription<RangedEvent>? _events;
  int? _length;
  var _closed = false;
  final Set<CancelToken> _hints = {};

  /// The bytes asked for ([NativeRangedReader.available] among it) that could
  /// not be fetched, for a reader that does not wait and so is not told: they do
  /// not come unless they are asked for again. A broadcast stream.
  Stream<ByteRange> get failures => _failures.stream;
  final StreamController<ByteRange> _failures = StreamController.broadcast();

  /// Its readers stopped reading for now: the fetches asked only as hints
  /// (bytes ahead, `hbc_reader_available`) stop, and a GET nobody else
  /// waits on is aborted. What landed stays; reads ask again as usual.
  /// Fetches a blocked read waits on (a player's) go on.
  void stopHints() {
    final hints = List.of(_hints);
    _hints.clear();
    for (final hint in hints) {
      hint.cancel();
    }
  }

  void _start() {
    _events = resource.events.listen((event) {
      if (_closed) return;
      switch (event) {
        case RangeLanded(:final range):
          _pushLength();
          hbcRangeLanded(id, range.start, range.end!);
        case RangesReset():
          hbcRangesReset(id);
          _pushLength();
      }
    });
    _pushLength();
    for (final (start, end) in resource.ranges.spans) {
      hbcRangeLanded(id, start, end);
    }
  }

  void _pushLength() {
    if (_closed) return;
    final total = resource.totalLength;
    if (total == null || total == _length) return;
    _length = total;
    hbcSetLength(id, total);
  }

  /// Whether [close] ran.
  bool get isClosed => _closed;

  /// Withdraws this publication from native readers and closes its handle.
  /// A key published again stays readable until its last publication
  /// closes. Idempotent.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final siblings = _owner._byId[id];
    if (siblings != null && siblings.remove(this) && siblings.isEmpty) {
      _owner._byId.remove(id);
    }
    hbcUnpublish(id);
    await _failures.close();
    await _events?.cancel();
    await resource.close();
  }
}

/// A native reader driven from Dart: the same blocking reads a player makes.
///
/// [read] and [length] with `wait` block the calling thread until bytes land,
/// so call them on a helper isolate, never on one that also serves
/// [NativeRangedReaders] (it would wait on itself). [cancel] works from any
/// isolate through [address].
final class NativeRangedReader {
  NativeRangedReader._(this._reader);

  /// Opens a reader on the published [key], or null when it is not
  /// published.
  static NativeRangedReader? open(BytesCacheKey key) {
    final reader = using(
      (arena) => hbcReaderOpen(key.value.toNativeUtf8(allocator: arena).cast()),
    );
    return reader == nullptr ? null : NativeRangedReader._(reader);
  }

  /// Wakes the reads blocked on the reader at [address] ([address] of an
  /// open reader, possibly in another isolate).
  static void cancelAt(int address) =>
      hbcReaderCancel(Pointer<HbcReader>.fromAddress(address));

  final Pointer<HbcReader> _reader;

  /// Address of the native reader, for [cancelAt].
  int get address => _reader.address;

  /// The length, or -1 when unknown; with [wait], blocks until known. A
  /// negative result below -1 is an `HBC_ERR_*` code.
  int length({bool wait = false}) => hbcReaderLength(_reader, wait ? 1 : 0);

  /// The end of the bytes present without a gap from [offset] ([offset]
  /// when the byte there is missing, or at or past the end); asks for the
  /// rest of [length] bytes when they are not all there. Never blocks. A
  /// negative result is an `HBC_ERR_*` code.
  int available(int offset, int length) =>
      hbcReaderAvailable(_reader, offset, length);

  /// Sets the priority missing bytes are fetched at.
  void setPriority(RequestPriority value) =>
      hbcReaderSetPriority(_reader, value.index);

  /// Reads up to [length] bytes at [offset], blocking while the first is
  /// missing. Empty at the end; throws [NativeReadException] on a negative
  /// result (cancelled, fetch failed, unpublished, IO).
  Uint8List read(int offset, int length) {
    final buffer = malloc<Uint8>(length);
    try {
      final count = hbcReaderRead(_reader, offset, buffer, length);
      if (count < 0) throw NativeReadException(count);
      return Uint8List.fromList(buffer.asTypedList(count));
    } finally {
      malloc.free(buffer);
    }
  }

  /// Wakes this reader's blocked reads with a cancel.
  void cancel() => hbcReaderCancel(_reader);

  /// Closes the reader; nothing may use it afterwards.
  void close() => hbcReaderClose(_reader);
}

/// A native read that ended without bytes.
final class NativeReadException implements Exception {
  /// The `HBC_ERR_*` [code].
  const NativeReadException(this.code);

  /// `-1` cancelled, `-2` fetch failed, `-3` unpublished, `-4` IO.
  final int code;

  /// Whether [NativeRangedReader.cancel] woke the read.
  bool get isCancelled => code == -1;

  @override
  String toString() => 'NativeReadException($code)';
}
