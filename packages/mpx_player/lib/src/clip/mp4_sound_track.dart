import 'dart:typed_data';

/// What the boxes of an MP4 say of its first sound track, where the system's
/// decoder does not: a browser decodes a file to whatever rate it is asked for
/// and tells no file without sound from a broken one, and Windows gives what the
/// encoder put before the sound as if it were sound.
final class Mp4SoundTrack {
  const Mp4SoundTrack._({required this.sampleRate, required this.before});

  /// Samples a second of one channel, or null when it says none.
  final int? sampleRate;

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
      return Mp4SoundTrack._(
        sampleRate: _rateOf(media.child('minf')?.child('stbl')?.child('stsd')),
        before: _beforeOf(
          track.child('edts')?.child('elst'),
          media.child('mdhd'),
        ),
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

  // Where in its samples the first edit begins that is not an empty one.
  static Duration _beforeOf(_Box? edits, _Box? head) {
    if (edits == null || head == null || edits.length < 8) return Duration.zero;
    final data = edits.data;
    // Times are of 64 bits in the later version of each box.
    final isHeadWide = head.length > 0 && data.getUint8(head.start) == 1;
    final scaleAt = isHeadWide ? 20 : 12;
    if (head.length < scaleAt + 4) return Duration.zero;
    final scale = data.getUint32(head.start + scaleAt);
    final isWide = data.getUint8(edits.start) == 1;
    final width = isWide ? 20 : 12;
    final count = data.getUint32(edits.start + 4);
    for (var i = 0; i < count; i++) {
      final at = edits.start + 8 + i * width;
      if (at + width > edits.end || scale == 0) break;
      final time = isWide
          ? data.getInt32(at + 8) * 0x100000000 + data.getUint32(at + 12)
          : data.getInt32(at + 4);
      if (time < 0) continue;
      return Duration(
        microseconds: (time * Duration.microsecondsPerSecond / scale).round(),
      );
    }
    return Duration.zero;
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
