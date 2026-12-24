import 'dart:typed_data';

import 'package:mpx_core/src/edit/frame_loop.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';

/// Small frame loops whose every pixel a formula gives, for the tests of who
/// writes or reads them.
///
/// The same loops are in the repository as files, for a reader that is not
/// written in Dart: `packages/mpx_core/test/edit/frame_loops/`.
enum FrameLoopSample {
  /// 48 x 32, a second at 10 frames.
  even(MediaDimensions(48, 32), Duration(seconds: 1), 10),

  /// An odd width, and a period that is no whole number of frames.
  odd(MediaDimensions(33, 20), Duration(milliseconds: 217), 30),

  /// One picture of one pixel.
  single(MediaDimensions(1, 1), Duration(milliseconds: 10), 30);

  const FrameLoopSample(this._size, this._period, this._frameRate);

  final MediaDimensions _size;
  final Duration _period;
  final int _frameRate;

  /// The name of its file in the repository.
  String get fileName => '$name.mpxf';

  /// Its size and timing.
  FrameLoop get loop =>
      FrameLoop(size: _size, period: _period, frameRate: _frameRate);

  /// The pixels of frame [index], premultiplied RGBA: [pixelAt] of each.
  Uint8List pixelsOf(int index) {
    final pixels = Uint8List(loop.bytesPerFrame);
    var at = 0;
    for (var y = 0; y < _size.height; y++) {
      for (var x = 0; x < _size.width; x++) {
        final (r, g, b, a) = pixelAt(index, x, y);
        pixels[at++] = r;
        pixels[at++] = g;
        pixels[at++] = b;
        pixels[at++] = a;
      }
    }
    return pixels;
  }

  /// The pixel of frame [index] at [x], [y], as red, green, blue, alpha. With
  /// `i` for the index:
  ///
  /// | Rows | Red | Green | Blue | Alpha |
  /// | --- | --- | --- | --- | --- |
  /// | the first quarter | 0 | 0 | 0 | 0 |
  /// | the second | (37x + 91y + 53i) % 256 | (17x + 5y + 29i) % 256 | (xy + i) % 256 | 255 |
  /// | the rest | 100 | (8i % 256) x 128 / 255 | 0 | 128 |
  ///
  /// A quarter is a whole number of rows; both divisions round down.
  (int, int, int, int) pixelAt(int index, int x, int y) {
    final quarter = _size.height ~/ 4;
    if (y < quarter) return (0, 0, 0, 0);
    if (y < quarter * 2) {
      return (
        (37 * x + 91 * y + 53 * index) % 256,
        (17 * x + 5 * y + 29 * index) % 256,
        (x * y + index) % 256,
        255,
      );
    }
    return (100, 8 * index % 256 * 128 ~/ 255, 0, 128);
  }

  /// Its file.
  Uint8List file() {
    final packer = FrameLoopPacker(loop);
    final frames = BytesBuilder();
    for (var i = 0; i < loop.length; i++) {
      frames.add(packer.add(pixelsOf(i)));
    }
    return (BytesBuilder()
          ..add(packer.head())
          ..add(frames.takeBytes()))
        .takeBytes();
  }

  /// [even]'s file damaged in each way a reader must refuse, by the name of
  /// its file in the repository. In all but `short_block` and `long_block` the
  /// head tells; in those two frame 1 does, and frame 0 is whole.
  static Map<String, Uint8List> damaged() {
    final whole = even.file();
    Uint8List altered(void Function(ByteData data) change, [int? length]) {
      final bytes = Uint8List.fromList(whole.sublist(0, length));
      change(ByteData.sublistView(bytes));
      return bytes;
    }

    final second = ByteData.sublistView(whole).getUint32(36, Endian.little);
    return {
      'empty.mpxf': Uint8List(0),
      'other_mark.mpxf': altered((data) => data.setUint8(0, 0x41)),
      'other_form.mpxf': altered((data) => data.setUint32(4, 2, Endian.little)),
      'no_head.mpxf': altered((data) {
        for (var i = 0; i < 32; i++) {
          data.setUint8(i, 0);
        }
      }),
      'cut_off.mpxf': altered((_) {}, whole.length - 7),
      'place_outside.mpxf': altered(
        (data) => data.setUint32(40, 0xFFFFFFF0, Endian.little),
      ),
      // Its first token says there are fewer, or more, than there are.
      'short_block.mpxf': altered((data) {
        for (var i = second; i < second + 24; i++) {
          data.setUint8(i, 0);
        }
      }),
      'long_block.mpxf': altered((data) {
        for (var i = second; i < second + 24; i++) {
          data.setUint8(i, 0xFF);
        }
      }),
    };
  }
}
