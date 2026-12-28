import 'dart:convert';
import 'dart:typed_data';

import 'package:mpx_core/mpx_core.dart';

/// One frame of a WebM: a VP9 packet of the colour, and one whose luma is the
/// alpha.
typedef WebmFrame = ({Uint8List colour, Uint8List alpha, bool isKey});

/// Writes a silent VP9 animation with transparency as a WebM file.
///
/// The container has no word for transparency in the codec, so the track says
/// that it has some (`AlphaMode`), and each block carries the alpha's packet
/// beside its own (`BlockAdditional` 1). Every length is written out, so a
/// reader needs no guess; times are in milliseconds.
abstract final class WebmWriter {
  // A block's time is 16 bits from its cluster's start.
  static const int _clusterMillis = 30000;

  /// The file of [frames], shown [frameRate] a second.
  static Uint8List write(
    List<WebmFrame> frames, {
    required MediaDimensions size,
    required int frameRate,
    required Duration duration,
  }) {
    int millisOf(int frame) =>
        (frame * Duration.millisecondsPerSecond / frameRate).round();

    final clusters = BytesBuilder(copy: false);
    var blocks = <Uint8List>[];
    var start = 0;
    void endCluster() => clusters.add(
      _master(_Id.cluster, [_uint(_Id.timestamp, start), ...blocks]),
    );
    for (final (index, frame) in frames.indexed) {
      final millis = millisOf(index);
      if (millis - start > _clusterMillis) {
        endCluster();
        blocks = [];
        start = millis;
      }
      blocks.add(
        _master(_Id.blockGroup, [
          _element(
            _Id.block,
            (BytesBuilder()
                  ..addByte(0x80 | _track)
                  ..add(
                    (ByteData(
                      2,
                    )..setInt16(0, millis - start)).buffer.asUint8List(),
                  )
                  ..addByte(0)
                  ..add(frame.colour))
                .takeBytes(),
          ),
          _master(_Id.blockAdditions, [
            _master(_Id.blockMore, [
              _uint(_Id.blockAddId, 1),
              _element(_Id.blockAdditional, frame.alpha),
            ]),
          ]),
          // What makes it no key frame: that it needs the one before.
          if (!frame.isKey)
            _int(_Id.referenceBlock, millisOf(index - 1) - millis),
        ]),
      );
    }
    endCluster();

    return (BytesBuilder(copy: false)
          ..add(
            _master(_Id.ebml, [
              _uint(_Id.ebmlVersion, 1),
              _uint(_Id.ebmlReadVersion, 1),
              _uint(_Id.ebmlMaxIdLength, 4),
              _uint(_Id.ebmlMaxSizeLength, 8),
              _text(_Id.docType, 'webm'),
              _uint(_Id.docTypeVersion, 4),
              _uint(_Id.docTypeReadVersion, 2),
            ]),
          )
          ..add(
            _master(_Id.segment, [
              _master(_Id.info, [
                _uint(_Id.timestampScale, 1000000),
                _float(_Id.duration, duration.inMicroseconds / 1000),
                _text(_Id.muxingApp, 'mpx'),
                _text(_Id.writingApp, 'mpx'),
              ]),
              _master(_Id.tracks, [
                _master(_Id.trackEntry, [
                  _uint(_Id.trackNumber, _track),
                  _uint(_Id.trackUid, _track),
                  _uint(_Id.trackType, 1),
                  _uint(_Id.flagLacing, 0),
                  _uint(
                    _Id.defaultDuration,
                    Duration.microsecondsPerSecond * 1000 ~/ frameRate,
                  ),
                  _uint(_Id.maxBlockAdditionId, 1),
                  _text(_Id.codecId, 'V_VP9'),
                  _master(_Id.video, [
                    _uint(_Id.pixelWidth, size.width),
                    _uint(_Id.pixelHeight, size.height),
                    _uint(_Id.alphaMode, 1),
                  ]),
                ]),
              ]),
              clusters.takeBytes(),
            ]),
          ))
        .takeBytes();
  }

  static const int _track = 1;

  // --- Elements: an id, the length, the content ---

  static Uint8List _element(int id, Uint8List content) =>
      (BytesBuilder(copy: false)
            ..add(_bigEndian(id))
            ..add(_length(content.length))
            ..add(content))
          .takeBytes();

  static Uint8List _master(int id, List<Uint8List> children) {
    final content = BytesBuilder(copy: false);
    children.forEach(content.add);
    return _element(id, content.takeBytes());
  }

  static Uint8List _uint(int id, int value) => _element(id, _bigEndian(value));

  static Uint8List _int(int id, int value) =>
      _element(id, (ByteData(2)..setInt16(0, value)).buffer.asUint8List());

  static Uint8List _float(int id, double value) =>
      _element(id, (ByteData(8)..setFloat64(0, value)).buffer.asUint8List());

  static Uint8List _text(int id, String value) =>
      _element(id, ascii.encode(value));

  // In as few bytes as it takes, one at least.
  static Uint8List _bigEndian(int value) {
    var bytes = 1;
    while (value >= 1 << 8 * bytes) {
      bytes++;
    }
    return Uint8List.fromList([
      for (var at = bytes - 1; at >= 0; at--) value >> 8 * at & 0xFF,
    ]);
  }

  // The place of the highest bit says how many bytes the length takes. All ones
  // mean an unknown one, so they are left out.
  static Uint8List _length(int value) {
    var bytes = 1;
    while (value >= (1 << 7 * bytes) - 1) {
      bytes++;
    }
    return Uint8List.fromList([
      for (var at = bytes - 1; at >= 0; at--)
        value >> 8 * at & 0xFF | (at == bytes - 1 ? 1 << 8 - bytes : 0),
    ]);
  }
}

abstract final class _Id {
  static const int ebml = 0x1A45DFA3;
  static const int ebmlVersion = 0x4286;
  static const int ebmlReadVersion = 0x42F7;
  static const int ebmlMaxIdLength = 0x42F2;
  static const int ebmlMaxSizeLength = 0x42F3;
  static const int docType = 0x4282;
  static const int docTypeVersion = 0x4287;
  static const int docTypeReadVersion = 0x4285;
  static const int segment = 0x18538067;
  static const int info = 0x1549A966;
  static const int timestampScale = 0x2AD7B1;
  static const int duration = 0x4489;
  static const int muxingApp = 0x4D80;
  static const int writingApp = 0x5741;
  static const int tracks = 0x1654AE6B;
  static const int trackEntry = 0xAE;
  static const int trackNumber = 0xD7;
  static const int trackUid = 0x73C5;
  static const int trackType = 0x83;
  static const int flagLacing = 0x9C;
  static const int defaultDuration = 0x23E383;
  static const int maxBlockAdditionId = 0x55EE;
  static const int codecId = 0x86;
  static const int video = 0xE0;
  static const int pixelWidth = 0xB0;
  static const int pixelHeight = 0xBA;
  static const int alphaMode = 0x53C0;
  static const int cluster = 0x1F43B675;
  static const int timestamp = 0xE7;
  static const int blockGroup = 0xA0;
  static const int block = 0xA1;
  static const int blockAdditions = 0x75A1;
  static const int blockMore = 0xA6;
  static const int blockAddId = 0xEE;
  static const int blockAdditional = 0xA5;
  static const int referenceBlock = 0xFB;
}
