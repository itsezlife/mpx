import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpx_core/src/audio/audio_waveform.dart';
import 'package:mpx_core/src/audio/ogg_opus_codec.dart';

/// An [OggOpusCodec] for tests: its files are a head and the plain samples, so
/// what is read is exactly what was written.
///
/// It gives bytes when a real one does, a page at a time, so a caller that
/// forgets [OggOpusEncoder.flush] or [OggOpusEncoder.finish] loses sound here
/// too. No other codec reads its files, nor it theirs.
final class FakeOggOpusCodec implements OggOpusCodec {
  /// Creates the codec.
  FakeOggOpusCodec({this.isAvailable = true});

  @override
  final bool isAvailable;

  /// The settings of every encoder started, oldest first.
  final List<OggOpusSettings> encoders = [];

  /// Fails what is asked next with this, while it is set. An encoder or a
  /// decoder that is open goes on.
  OggOpusFailed? failure;

  void _check() {
    if (!isAvailable) throw const OggOpusFailed(OggOpusFailed.unavailable);
    if (failure case final failure?) throw failure;
  }

  @override
  Future<OggOpusEncoder> startEncoder(OggOpusSettings settings) async {
    _check();
    encoders.add(settings);
    return _FakeEncoder(settings);
  }

  @override
  Future<OggOpusDecoder> openDecoder(Uint8List file) async {
    _check();
    return _FakeDecoder(_FakeFile.read(file));
  }

  @override
  Future<AudioWaveform> waveformOf(
    Uint8List file, {
    int length = AudioWaveform.standardLength,
  }) async {
    _check();
    final builder = AudioWaveformBuilder(length: length)
      ..add(_FakeFile.read(file).samples);
    return builder.waveform;
  }

  @override
  Future<Uint8List> crop(
    Uint8List file, {
    required int start,
    required int end,
  }) async {
    _check();
    final whole = _FakeFile.read(file);
    final from = start.clamp(0, whole.length);
    final to = end.clamp(0, whole.length);
    if (from >= to) throw const OggOpusFailed(OggOpusFailed.emptyRange);
    return _FakeFile(
      whole.channels,
      Float32List.sublistView(
        whole.samples,
        from * whole.channels,
        to * whole.channels,
      ),
    ).toBytes();
  }

  @override
  Future<Uint8List> join(List<Uint8List> files) async {
    _check();
    if (files.isEmpty) {
      throw ArgumentError.value(files, 'files', 'Nothing to join.');
    }
    final parts = files.map(_FakeFile.read).toList();
    final channels = parts.first.channels;
    if (parts.any((part) => part.channels != channels)) {
      throw const OggOpusFailed(OggOpusFailed.mismatched);
    }
    return _FakeFile(
      channels,
      Float32List.fromList([for (final part in parts) ...part.samples]),
    ).toBytes();
  }

  /// A file with [samples] of [channels] channels, interleaved: what a decoder
  /// test needs and an encoder, which has one channel, cannot write.
  static Uint8List fileOf(Float32List samples, {int channels = 1}) =>
      _FakeFile(channels, samples).toBytes();
}

/// Eight bytes of head, the channels in the last, then the samples.
final class _FakeFile {
  const _FakeFile(this.channels, this.samples);

  factory _FakeFile.read(Uint8List bytes) {
    if (bytes.length < _head.length + 1) {
      throw const OggOpusFailed(OggOpusFailed.unreadable);
    }
    for (final (at, byte) in _head.indexed) {
      if (bytes[at] != byte) {
        throw const OggOpusFailed(OggOpusFailed.unreadable);
      }
    }
    final channels = bytes[_head.length];
    final body = Uint8List.fromList(
      Uint8List.sublistView(bytes, _head.length + 1),
    );
    // A file cut short ends with its last whole sample.
    final count = body.length ~/ (4 * channels) * channels;
    return _FakeFile(channels, Float32List.sublistView(body, 0, count * 4));
  }

  static const List<int> _head = [0x46, 0x41, 0x4B, 0x45, 0x4F, 0x50, 0x55];

  final int channels;
  final Float32List samples;

  int get length => samples.length ~/ channels;

  Uint8List toBytes() => Uint8List.fromList([
    ..._head,
    channels,
    ...Uint8List.sublistView(samples),
  ]);
}

final class _FakeEncoder implements OggOpusEncoder {
  _FakeEncoder(OggOpusSettings settings)
    : _page = math.max(
        OggOpusCodec.packetLength,
        settings.pageDuration.inMicroseconds *
            OggOpusCodec.sampleRate ~/
            Duration.microsecondsPerSecond,
      );

  final int _page;
  final List<double> _pending = [];
  bool _isStarted = false;
  bool _isClosed = false;

  void _check() {
    if (_isClosed) throw StateError('The encoder is closed.');
  }

  Uint8List _take(int count) {
    final samples = Float32List.fromList(_pending.sublist(0, count));
    _pending.removeRange(0, count);
    if (_isStarted) return Uint8List.sublistView(samples);
    _isStarted = true;
    return _FakeFile(1, samples).toBytes();
  }

  @override
  Future<Uint8List> add(Float32List samples) async {
    _check();
    _pending.addAll(samples);
    return _take(_pending.length ~/ _page * _page);
  }

  @override
  Future<Uint8List> flush() async {
    _check();
    const packet = OggOpusCodec.packetLength;
    return _take(_pending.length ~/ packet * packet);
  }

  @override
  Future<Uint8List> finish() async {
    _check();
    _isClosed = true;
    return _take(_pending.length);
  }

  @override
  Future<void> close() async => _isClosed = true;
}

final class _FakeDecoder implements OggOpusDecoder {
  _FakeDecoder(this._file);

  final _FakeFile _file;
  int _position = 0;
  bool _isClosed = false;

  void _check() {
    if (_isClosed) throw StateError('The decoder is closed.');
  }

  @override
  int get channels => _file.channels;

  @override
  int get length => _file.length;

  @override
  int get position => _position;

  @override
  Future<Float32List> read(int count) async {
    _check();
    RangeError.checkNotNegative(count, 'count');
    final start = _position;
    _position = math.min(start + count, length);
    return _file.samples.sublist(start * channels, _position * channels);
  }

  @override
  Future<void> seek(int position) async {
    _check();
    _position = position.clamp(0, length);
  }

  @override
  Future<void> close() async => _isClosed = true;
}
