import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_video_decoder/src/animation/webm_writer.dart';

/// An element read back: its id, and its content or its children.
typedef _Element = ({int id, Uint8List content});

List<_Element> _children(Uint8List bytes) {
  final elements = <_Element>[];
  var at = 0;
  int number({required bool keepsMark}) {
    final first = bytes[at];
    var length = 1;
    while (first & (0x80 >> length - 1) == 0) {
      length++;
    }
    var value = keepsMark ? first : first & (0xFF >> length);
    for (var i = 1; i < length; i++) {
      value = value << 8 | bytes[at + i];
    }
    at += length;
    return value;
  }

  while (at < bytes.length) {
    final id = number(keepsMark: true);
    final length = number(keepsMark: false);
    expect(at + length, lessThanOrEqualTo(bytes.length));
    elements.add((
      id: id,
      content: Uint8List.sublistView(bytes, at, at + length),
    ));
    at += length;
  }
  return elements;
}

Uint8List _only(Uint8List bytes, int id) =>
    _children(bytes).singleWhere((element) => element.id == id).content;

int _number(Uint8List content) =>
    content.fold(0, (value, byte) => value << 8 | byte);

void main() {
  Uint8List write(int count, {int rate = 30, int bytes = 5}) =>
      WebmWriter.write(
        [
          for (var i = 0; i < count; i++)
            (
              colour: Uint8List(bytes)..fillRange(0, bytes, i % 256),
              alpha: Uint8List(2)..fillRange(0, 2, 255 - i % 256),
              isKey: i == 0,
            ),
        ],
        size: const MediaDimensions(512, 300),
        frameRate: rate,
        duration: Duration(microseconds: count * 1000000 ~/ rate),
      );

  test('a file says what it is, and that it has transparency', () {
    final [header, segment] = _children(write(3));
    expect(header.id, 0x1A45DFA3);
    expect(String.fromCharCodes(_only(header.content, 0x4282)), 'webm');
    final info = _only(segment.content, 0x1549A966);
    expect(ByteData.sublistView(_only(info, 0x4489)).getFloat64(0), 100);
    final track = _only(_only(segment.content, 0x1654AE6B), 0xAE);
    expect(String.fromCharCodes(_only(track, 0x86)), 'V_VP9');
    expect(_number(_only(track, 0x55EE)), 1);
    final video = _only(track, 0xE0);
    expect(_number(_only(video, 0xB0)), 512);
    expect(_number(_only(video, 0xBA)), 300);
    expect(_number(_only(video, 0x53C0)), 1);
  });

  // Every frame of a file: its time, both packets and what it refers to.
  List<({int millis, Uint8List colour, Uint8List alpha, int? reference})>
  frames(Uint8List file) => [
    for (final cluster in _children(_children(file).last.content))
      if (cluster.id == 0x1F43B675)
        for (final group in _children(cluster.content))
          if (group.id == 0xA0)
            (() {
              final parts = _children(group.content);
              final block = _only(group.content, 0xA1);
              expect(block[0], 0x81);
              expect(block[3], 0);
              final more = _only(_only(group.content, 0x75A1), 0xA6);
              expect(_number(_only(more, 0xEE)), 1);
              final reference = parts
                  .where((part) => part.id == 0xFB)
                  .firstOrNull;
              return (
                millis:
                    _number(_only(cluster.content, 0xE7)) +
                    ByteData.sublistView(block).getInt16(1),
                colour: Uint8List.sublistView(block, 4),
                alpha: _only(more, 0xA5),
                reference: reference == null
                    ? null
                    : ByteData.sublistView(reference.content).getInt16(0),
              );
            })(),
  ];

  test('each frame has its time, both packets and the one it needs', () {
    final read = frames(write(90, bytes: 300));
    expect(read, hasLength(90));
    for (final (index, frame) in read.indexed) {
      expect(frame.millis, (index * 1000 / 30).round());
      expect(frame.colour, hasLength(300));
      expect(frame.colour.first, index);
      expect(frame.alpha, [255 - index, 255 - index]);
      expect(
        frame.reference,
        index == 0 ? null : read[index - 1].millis - frame.millis,
      );
    }
  });

  test('a long one goes on in another cluster', () {
    final read = frames(write(80, rate: 2));
    expect(
      [for (final frame in read) frame.millis],
      [for (var i = 0; i < 80; i++) i * 500],
    );
  });
}
