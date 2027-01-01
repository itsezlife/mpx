import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_speech/src/live/heard_sound.dart';

void main() {
  /// Counts up, so that each sample tells its own place.
  Int16List counting(int from, int count) =>
      Int16List.fromList([for (var i = 0; i < count; i++) (from + i) % 30000]);

  HeardSound soundOf(int length) {
    final sound = HeardSound();
    for (var at = 0; at < length; at += 700) {
      sound.add(counting(at, length - at < 700 ? length - at : 700));
    }
    return sound;
  }

  double at(int place) => (place % 30000) / 32768;

  test('gives back what it was given', () {
    final sound = soundOf(40000);
    expect(sound.length, 40000);
    final piece = sound.read(15990, 40000, most: 100);
    // A piece ends where the next begins.
    expect(piece, hasLength(10));
    expect(piece.first, at(15990));
    expect(sound.read(16000, 16005), [
      for (var i = 16000; i < 16005; i++) at(i),
    ]);
    expect(sound.read(40000, 50000), isEmpty);
    final all = sound.readAll([(start: 15000, end: 17000)]);
    expect(all, hasLength(2000));
    expect(all.last, at(16999));
    expect(
      sound.readAll([(start: 0, end: 10), (start: 100, end: 200)], most: 20),
      hasLength(20),
    );
  });

  test('forgets a silence, and is broken there', () {
    final sound = soundOf(100000)..forget(20000, 70000);
    expect(sound.length, 50000);
    expect(sound.breakAfter(0), (at: 20000, next: 70000));
    expect(sound.beginning(20000), 70000);
    expect(sound.beginning(30000), 70000);
    expect(sound.read(20000, 100000), isEmpty);
    expect(sound.read(19990, 100000), hasLength(10));
    expect(sound.read(70000, 70001), [at(70000)]);
    // One after the other is one.
    sound.forget(70000, 90000);
    expect(sound.breakAfter(0), (at: 20000, next: 90000));
    expect(sound.breakAfter(20000), isNull);
    sound.add(counting(100000, 10));
    expect(sound.read(100000, 100001), [at(100000)]);
    expect(sound.end, 100010);
  });

  test('a pause breaks it, once', () {
    final sound = HeardSound()..pause();
    expect(sound.breakAfter(-1), isNull);
    sound
      ..add(counting(0, 100))
      ..pause()
      ..pause()
      ..add(counting(100, 100));
    expect(sound.breakAfter(0), (at: 100, next: 100));
    expect(sound.beginning(100), 100);
    expect(sound.breakAfter(100), isNull);
  });

  test('forgets what is too old', () {
    final sound = soundOf(50000)..forgetBefore(33000);
    expect((sound.start, sound.end, sound.length), (33000, 50000, 17000));
    expect(sound.beginning(0), 33000);
    expect(sound.read(33000, 33001), [at(33000)]);
    expect(sound.readAll([(start: 0, end: 33010)]), hasLength(10));
  });
}
