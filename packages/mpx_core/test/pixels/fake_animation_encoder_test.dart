import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

void main() {
  AnimationEncoderContract.run(() {
    final files = <String, Uint8List>{};
    FakeAnimationEncoder encoder({required bool isAvailable}) =>
        FakeAnimationEncoder(
          read: (path) => files[path],
          write: (path, bytes) => files[path] = bytes,
          isAvailable: isAvailable,
        );
    return AnimationEncoderHarness(
      encoder: encoder(isAvailable: true),
      unavailable: encoder(isAvailable: false),
      pathOf: (name) => name,
      write: (path, bytes) => files[path] = bytes,
      read: (path) => files[path],
      decode: (path) => FakeAnimationEncoder.decode(files[path]!),
    );
  });

  test('an animation has a frame for each one begun within its time', () {
    AnimationSpec spec(int milliseconds, {int rate = 30}) => AnimationSpec(
      duration: Duration(milliseconds: milliseconds),
      frameRate: rate,
    );
    expect(spec(3000).length, 90);
    expect(spec(1000, rate: 24).length, 24);
    expect(spec(1010).length, 31);
    expect(spec(1).length, 1);
    expect(spec(0).length, 1);
    expect(spec(3000).timeOf(45), const Duration(milliseconds: 1500));
  });

  test('the index of a loop reads one frame at a time', () {
    final file = FrameLoopSample.odd.file();
    final start = Uint8List.sublistView(file, 0, FrameLoopIndex.fixedHeadBytes);
    final head = Uint8List.sublistView(
      file,
      0,
      FrameLoopIndex.headBytesOf(start),
    );
    final index = FrameLoopIndex.read(head, length: file.length);
    expect(index.loop, FrameLoopSample.odd.loop);
    final place = index.placeOf(3);
    expect(
      index.unpack(Uint8List.sublistView(file, place.start, place.end)),
      FrameLoopSample.odd.pixelsOf(3),
    );
    expect(
      () => FrameLoopIndex.read(head, length: file.length - 1),
      throwsFormatException,
    );
    expect(
      () => FrameLoopIndex.read(start, length: file.length),
      throwsFormatException,
    );
  });
}
