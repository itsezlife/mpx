import 'dart:typed_data';

/// What the boxes of an MP4 say of its first sound track, where the system's
/// decoder does not: a browser decodes a file to whatever rate it is asked for
/// and tells no file without sound from a broken one, and Windows and an older
/// Android give a track from its first sample on, whenever that is heard.
final class Mp4SoundTrack {
  const Mp4SoundTrack._({
    required this.sampleRate,
    required this.start,
    required this.before,
  });

  /// Samples a second of one channel, or null when it says none.
  final int? sampleRate;

  /// When the track begins, in the time of the file.
  final Duration start;

  /// How much of its samples comes before the track begins: an encoder's
  /// priming, or what was cut off.
  final Duration before;

  /// Whether [file] is an MP4 or a QuickTime file at all.
  static bool isMp4(Uint8List file) =>
      _Box.of(ByteData.sublistView(file), 0, file.length)
          .take(1)
          .any(
            (box) => const {'ftyp', 'moov', 'mdat', 'wide'}.contains(box.type),
          );

  /// Whether the MP4 [file] says what tracks it has.
  static bool hasTracks(Uint8List file) =>
      _tracksOf(ByteData.sublistView(file)).isNotEmpty;

  /// The first sound track of the MP4 [file], or null when it has none that can
  /// be found.
  static Mp4SoundTrack? of(Uint8List file) {
    final data = ByteData.sublistView(file);
    for (final track in _tracksOf(data)) {
      final media = track.child('mdia');
      final handler = media?.child('hdlr');
      // A version and flags, a number of no use, then the kind.
      if (media == null || handler == null || handler.length < 12) continue;
      if (_Box.typeAt(data, handler.start + 8) != 'soun') continue;
      final (:start, :before) = _editsOf(
        track.child('edts')?.child('elst'),
        file: _scaleOf(_movieOf(data)?.child('mvhd')),
        media: _scaleOf(media.child('mdhd')),
      );
      return Mp4SoundTrack._(
        sampleRate: _rateOf(media.child('minf')?.child('stbl')?.child('stsd')),
        start: start,
        before: before,
      );
    }
    return null;
  }

  static Iterable<_Box> _tracksOf(ByteData data) =>
      _Box.of(data, 0, data.lengthInBytes)
          .where((box) => box.type == 'moov')
          .expand((moov) => moov.boxes)
          .where((box) => box.type == 'trak');

  // The first sample entry begins 8 bytes in. Its rate is 32 bytes into it, a
  // number of 16 bits with a fraction of 16.
  static int? _rateOf(_Box? entries) {
    const at = 8 + 32;
    if (entries == null || entries.length < at + 4) return null;
    final rate = entries.data.getUint32(entries.start + at) >> 16;
    return rate == 0 ? null : rate;
  }

  static _Box? _movieOf(ByteData data) => _Box.of(
    data,
    0,
    data.lengthInBytes,
  ).where((box) => box.type == 'moov').firstOrNull;

  // How many units of time a second has, by the head of the file or of a track.
  static int _scaleOf(_Box? head) {
    if (head == null || head.length < 24) return 0;
    // Times are of 64 bits in the later version of each box.
    final isWide = head.data.getUint8(head.start) == 1;
    return head.data.getUint32(head.start + (isWide ? 20 : 12));
  }

  // The empty edits a track begins with, and where in its samples the first
  // other one begins. [file] and [media] are the units of the two.
  static ({Duration start, Duration before}) _editsOf(
    _Box? edits, {
    required int file,
    required int media,
  }) {
    var empty = 0;
    var before = 0;
    if (edits != null && edits.length >= 8 && file > 0 && media > 0) {
      final data = edits.data;
      final isWide = data.getUint8(edits.start) == 1;
      final width = isWide ? 20 : 12;
      final count = data.getUint32(edits.start + 4);
      for (var i = 0; i < count; i++) {
        final at = edits.start + 8 + i * width;
        if (at + width > edits.end) break;
        final (length, time) = isWide
            ? (
                data.getUint32(at) * 0x100000000 + data.getUint32(at + 4),
                data.getInt32(at + 8) * 0x100000000 + data.getUint32(at + 12),
              )
            : (data.getUint32(at), data.getInt32(at + 4));
        if (time >= 0) {
          before = time;
          break;
        }
        empty += length;
      }
    }
    Duration time(int units, int scale) => scale == 0
        ? Duration.zero
        : Duration(
            microseconds: (units * Duration.microsecondsPerSecond / scale)
                .round(),
          );
    return (start: time(empty, file), before: time(before, media));
  }
}

/// A box of an MP4: where what is in it starts and ends.
final class _Box {
  const _Box(this.data, this.type, this.start, this.end);

  final ByteData data;
  final String type;
  final int start;
  final int end;

  int get length => end - start;

  Iterable<_Box> get boxes => of(data, start, end);

  _Box? child(String type) =>
      boxes.where((box) => box.type == type).firstOrNull;

  static String typeAt(ByteData data, int at) =>
      String.fromCharCodes([for (var i = 0; i < 4; i++) data.getUint8(at + i)]);

  /// The boxes between [start] and [end], up to the first that makes no sense.
  static Iterable<_Box> of(ByteData data, int start, int end) sync* {
    var at = start;
    while (end - at >= 8) {
      var head = 8;
      var size = data.getUint32(at);
      if (size == 1 && end - at >= 16) {
        // A length of 64 bits, read in halves: the web has no such number.
        head = 16;
        size = data.getUint32(at + 8) * 0x100000000 + data.getUint32(at + 12);
      } else if (size == 0) {
        // To the end of the file.
        size = end - at;
      }
      if (size < head || size > end - at) return;
      yield _Box(data, typeAt(data, at + 4), at + head, at + size);
      at += size;
    }
  }
}
