import 'dart:typed_data';
import 'dart:ui' as ui;

/// A frame of the turned clip, read back: which one it is by its grey, and
/// the corners that tell whether it is upright.
final class GreyFrame {
  GreyFrame._(this._pixels, this._width, this._height);

  /// Reads [image]; it stays the caller's.
  static Future<GreyFrame> of(ui.Image image) async {
    final data = await image.toByteData();
    return GreyFrame._(
      data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      image.width,
      image.height,
    );
  }

  /// How long a frame of the clip shows.
  static const Duration duration = Duration(milliseconds: 40);

  final Uint8List _pixels;
  final int _width;
  final int _height;

  /// The pixel at a share of the picture: red, green, blue.
  List<int> at(double x, double y) {
    final start = ((y * _height).floor() * _width + (x * _width).floor()) * 4;
    return _pixels.sublist(start, start + 3);
  }

  // Green follows the luma closest.
  int _at(double x, double y) => at(x, y)[1];

  /// The frame's index: its luma is 30 more, in the video range.
  int get index => (_at(0.5, 0.6) * 219 / 255 + 16 - 30).round();

  /// Grey of the corners.
  int get topLeft => _at(0.1, 0.1);
  int get topRight => _at(0.9, 0.1);
  int get bottomLeft => _at(0.1, 0.9);
  int get bottomRight => _at(0.9, 0.9);
}
