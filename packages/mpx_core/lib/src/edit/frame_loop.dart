/// A frame loop: the pictures of something that moves, one after another in
/// one file, for a video export to lay over its frames.
///
/// ## The file, form 1
///
/// Whole numbers are 32 bits, unsigned, little-endian.
///
/// | At | Field |
/// | --- | --- |
/// | 0 | the bytes `MPXF` |
/// | 4 | the form, 1 |
/// | 8 | width of a frame in pixels, 1 to 8192 |
/// | 12 | height, the same |
/// | 16 | frames a second, 1 to 240 |
/// | 20 | the period in microseconds: when the loop begins again |
/// | 24 | the number of frames, `n` |
/// | 28 | 0 |
/// | 32 | `n + 1` places, in bytes from the start of the file: where each frame begins, then where the last one ends, which is the end of the file |
/// | 36 + 4n | the frames, one after another, nothing between them |
///
/// A frame is one lz4 block (the bare block format, no frame around it) and
/// unpacks to exactly `width x height x 4` bytes: red, green, blue, alpha in
/// sRGB, the colours premultiplied by the alpha, rows from top to bottom
/// without padding. A block holds to the format's rules for its end, so any
/// decoder of the format reads it.
///
/// ## Reading it
///
/// The frame at a time is [FrameLoop.frameAt]'s: a reader does that
/// arithmetic, in whole numbers, and no other.
///
/// A reader refuses a file with another mark or form, with a place outside
/// the file or before the one it follows, and a frame that does not unpack to
/// its exact size. The export fails then; it never shows a wrong frame.
///
/// Another form gets another number here. What it means stays between this
/// library and one reader on each platform: a recipe, a plan and a channel
/// say which file, and never how it is written.
library;

import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:mpx_core/src/edit/lz4_block.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';

/// The size and the timing of a frame loop.
@immutable
final class FrameLoop {
  /// Describes a loop; throws an [ArgumentError] when anything is not above
  /// zero or beyond what a file holds.
  FrameLoop({
    required this.size,
    required this.period,
    required this.frameRate,
  }) {
    if (!_isSide(size.width) || !_isSide(size.height)) {
      throw ArgumentError.value(size, 'size', 'Not 1 to $maxSide');
    }
    if (!_isRate(frameRate)) {
      throw ArgumentError.value(frameRate, 'frameRate', 'Not 1 to $maxRate');
    }
    if (!_isPeriod(period.inMicroseconds)) {
      throw ArgumentError.value(period, 'period', 'Not a period');
    }
  }

  /// The most pixels of a side: far above what an overlay has, so that a
  /// damaged file asks for no great memory.
  static const int maxSide = 8192;

  /// The most frames a second.
  static const int maxRate = 240;

  static bool _isSide(int pixels) => pixels > 0 && pixels <= maxSide;
  static bool _isRate(int rate) => rate > 0 && rate <= maxRate;
  static bool _isPeriod(int micros) => micros > 0 && micros <= 0xFFFFFFFF;

  /// The size of every frame.
  final MediaDimensions size;

  /// When the loop begins again. It need not be a whole number of frames: the
  /// last one is then shown for less.
  final Duration period;

  /// Frames a second.
  final int frameRate;

  /// How many frames there are: one for each `1 / frameRate` begun within the
  /// [period].
  int get length =>
      (period.inMicroseconds - 1) *
          frameRate ~/
          Duration.microsecondsPerSecond +
      1;

  /// Where in the loop frame [index] is: the time its picture is asked for.
  Duration timeOf(int index) => Duration(
    microseconds: index * Duration.microsecondsPerSecond ~/ frameRate,
  );

  /// The frame shown at [time] since the output began.
  ///
  /// Half a millisecond is added first. Containers count time in coarse steps,
  /// so the time of a frame may have been rounded to just before it.
  int frameAt(Duration time) =>
      (time.inMicroseconds + 500) %
      period.inMicroseconds *
      frameRate ~/
      Duration.microsecondsPerSecond;

  /// The bytes of one unpacked frame.
  int get bytesPerFrame => size.width * size.height * 4;

  @override
  bool operator ==(Object other) =>
      other is FrameLoop &&
      other.size == size &&
      other.period == period &&
      other.frameRate == frameRate;

  @override
  int get hashCode => Object.hash(size, period, frameRate);

  @override
  String toString() => 'FrameLoop($size, $period at $frameRate)';
}

/// Packs the frames of a loop into its file, one at a time, holding none.
///
/// Who has it writes: each packed frame after the one before from
/// [headLength] on, and [head] at the start of the file last. A file without
/// its head is no loop, so one that was given up cannot be taken for one.
final class FrameLoopPacker {
  /// Begins [loop].
  FrameLoopPacker(this.loop);

  /// What is packed.
  final FrameLoop loop;

  final Lz4Block _block = Lz4Block();
  final List<int> _places = [];
  late final Uint8List _packed = Uint8List(Lz4Block.bound(loop.bytesPerFrame));
  late int _end = headLength;

  /// Where the first frame goes.
  int get headLength => _Head.lengthFor(loop.length);

  /// The length of the file so far, its head with it.
  int get bytes => _end;

  /// Packs the next frame, premultiplied RGBA. What it gives is good until the
  /// next call.
  ///
  /// Throws an [ArgumentError] when [pixels] are not one frame's, a
  /// [StateError] when all frames are there.
  Uint8List add(Uint8List pixels) {
    if (pixels.length != loop.bytesPerFrame) {
      throw ArgumentError.value(pixels.length, 'pixels', 'Not one frame');
    }
    if (_places.length == loop.length) throw StateError('The loop is full.');
    // Words are read out of it, which needs it on a word.
    final whole = pixels.offsetInBytes % 4 == 0
        ? pixels
        : Uint8List.fromList(pixels);
    final length = _block.pack(whole, _packed);
    _places.add(_end);
    _end += length;
    return Uint8List.sublistView(_packed, 0, length);
  }

  /// The head of the file, [headLength] bytes. Throws a [StateError] before
  /// all frames are there.
  Uint8List head() {
    if (_places.length != loop.length) {
      throw StateError('${_places.length} of ${loop.length} frames.');
    }
    return _Head.write(loop, [..._places, _end]);
  }
}

/// The file of a loop, read in Dart: for tools and tests, which have it whole.
/// Exports read theirs natively, and who reads frame after frame in Dart uses
/// a [FrameLoopIndex].
final class FrameLoopFile {
  FrameLoopFile._(this._bytes, this._index);

  /// Reads the head of a file. Throws a [FormatException] when it is not a
  /// loop, or one of a form this code does not know.
  factory FrameLoopFile.read(Uint8List bytes) =>
      FrameLoopFile._(bytes, FrameLoopIndex.read(bytes, length: bytes.length));

  final Uint8List _bytes;
  final FrameLoopIndex _index;

  /// What is in it.
  FrameLoop get loop => _index.loop;

  /// The pixels of frame [index], premultiplied RGBA. Throws a
  /// [FormatException] when they are damaged.
  Uint8List pixelsOf(int index) {
    final (:start, :end) = _index.placeOf(index);
    return _index.unpack(Uint8List.sublistView(_bytes, start, end));
  }
}

/// Where the frames of a loop's file are, for a reader that takes one at a
/// time and never holds the file.
final class FrameLoopIndex {
  FrameLoopIndex._(this.loop, this._places);

  /// Reads the [head] of a file of [length] bytes, which [headBytesOf] says
  /// how long it is. Throws a [FormatException] when it is not a loop, or one
  /// of a form this code does not know.
  factory FrameLoopIndex.read(Uint8List head, {required int length}) {
    final (loop, places) = _Head.read(head, length);
    return FrameLoopIndex._(loop, places);
  }

  /// How many bytes at the start of a file [headBytesOf] needs.
  static const int fixedHeadBytes = _Head._fixed;

  /// The length of the whole head that begins with [start]. Throws a
  /// [FormatException] when no loop begins so.
  static int headBytesOf(Uint8List start) =>
      _Head.lengthFor(_Head.readLoop(start).length);

  final List<int> _places;

  /// What is in the file.
  final FrameLoop loop;

  /// Where in the file frame [index] is packed, its end not included.
  ({int start, int end}) placeOf(int index) =>
      (start: _places[index], end: _places[index + 1]);

  /// The pixels of a frame from its [packed] bytes, premultiplied RGBA. Throws
  /// a [FormatException] when they are damaged.
  Uint8List unpack(Uint8List packed) =>
      Lz4Block.unpack(packed, loop.bytesPerFrame);
}

abstract final class _Head {
  static const List<int> _mark = [0x4D, 0x50, 0x58, 0x46]; // MPXF
  static const int _form = 1;
  static const int _fixed = 32;

  static int lengthFor(int frames) => _fixed + (frames + 1) * 4;

  static Uint8List write(FrameLoop loop, List<int> places) {
    final data = ByteData(lengthFor(loop.length));
    void put(int at, int value) => data.setUint32(at, value, Endian.little);
    for (var i = 0; i < 4; i++) {
      data.setUint8(i, _mark[i]);
    }
    put(4, _form);
    put(8, loop.size.width);
    put(12, loop.size.height);
    put(16, loop.frameRate);
    put(20, loop.period.inMicroseconds);
    put(24, loop.length);
    for (var i = 0; i < places.length; i++) {
      put(_fixed + i * 4, places[i]);
    }
    return data.buffer.asUint8List();
  }

  // The loop a head begins with; its number of frames is held to its timing.
  static FrameLoop readLoop(Uint8List bytes) {
    if (bytes.length < _fixed) throw const FormatException('Not a frame loop.');
    final data = ByteData.sublistView(bytes);
    int take(int at) => data.getUint32(at, Endian.little);
    for (var i = 0; i < 4; i++) {
      if (bytes[i] != _mark[i]) {
        throw const FormatException('Not a frame loop.');
      }
    }
    if (take(4) != _form) {
      throw FormatException('A frame loop of an unknown form: ${take(4)}.');
    }
    final (width, height, rate, period) = (
      take(8),
      take(12),
      take(16),
      take(20),
    );
    if (!FrameLoop._isSide(width) ||
        !FrameLoop._isSide(height) ||
        !FrameLoop._isRate(rate) ||
        !FrameLoop._isPeriod(period)) {
      throw const FormatException('A damaged frame loop: its size or timing.');
    }
    final loop = FrameLoop(
      size: MediaDimensions(width, height),
      frameRate: rate,
      period: Duration(microseconds: period),
    );
    final frames = take(24);
    if (frames != loop.length) {
      throw FormatException('A damaged frame loop: $frames frames.');
    }
    return loop;
  }

  static (FrameLoop, List<int>) read(Uint8List bytes, int length) {
    final loop = readLoop(bytes);
    final frames = loop.length;
    if (bytes.length < lengthFor(frames)) {
      throw FormatException('A damaged frame loop: $frames frames.');
    }
    final data = ByteData.sublistView(bytes);
    int take(int at) => data.getUint32(at, Endian.little);
    final places = [for (var i = 0; i <= frames; i++) take(_fixed + i * 4)];
    var before = lengthFor(frames);
    if (places.first != before || places.last != length) {
      throw const FormatException('A damaged frame loop: its length.');
    }
    for (final place in places.skip(1)) {
      if (place <= before) {
        throw const FormatException('A damaged frame loop: its places.');
      }
      before = place;
    }
    return (loop, places);
  }
}
