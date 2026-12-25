import 'dart:typed_data';

import 'package:meta/meta.dart';

/// The lz4 block format, as far as a frame loop needs it: pixels in, one
/// block without a frame around it out, and back.
///
/// Packing is greedy over whole 32-bit words, a pixel each. That finds less
/// than a byte-wise search would and is about four times faster, and flat
/// areas, which is what a frame has much of, pack as well either way.
///
/// Internal to the package: `FrameLoopPacker` and `FrameLoopFile` are what
/// uses it.
@internal
final class Lz4Block {
  /// A packer with its table, to keep for a whole loop.
  Lz4Block();

  static const int _tableBits = 13;

  // Offsets are 16 bits of bytes.
  static const int _furthest = 0xFFFF >> 2;

  // The format wants the last 5 bytes literal and no match to begin in the
  // last 12: four words held back meet both.
  static const int _heldBack = 4;

  final Uint32List _table = Uint32List(1 << _tableBits);

  /// The most bytes [length] bytes pack to.
  static int bound(int length) => length + length ~/ 255 + 16;

  /// Packs [source], whole words, into [target] ([bound] bytes long) and says
  /// how many bytes that took.
  int pack(Uint8List source, Uint8List target) {
    final words = Uint32List.sublistView(source);
    final table = _table..fillRange(0, _table.length, 0);
    final limit = words.length - _heldBack;
    var out = 0;
    var literalFrom = 0;
    var misses = 0;
    // Word 0 is always a literal: an empty slot of the table means it.
    var at = 1;

    void length(int value) {
      var rest = value - 15;
      if (rest < 0) return;
      for (; rest >= 255; rest -= 255) {
        target[out++] = 255;
      }
      target[out++] = rest;
    }

    while (at < limit) {
      final word = words[at];
      final slot = _hash(word);
      final seen = table[slot];
      table[slot] = at;
      if (words[seen] != word || at - seen > _furthest) {
        // The longer nothing is found, the wider the steps: noise goes by.
        at += 1 + (misses++ >> 5);
        continue;
      }
      misses = 0;
      final back = at - seen;
      var from = at;
      while (from > literalFrom &&
          from > back &&
          words[from - 1] == words[from - 1 - back]) {
        from--;
      }
      var end = at + 1;
      while (end < limit && words[end] == words[end - back]) {
        end++;
      }

      final literals = (from - literalFrom) * 4;
      final match = (end - from) * 4 - 4;
      target[out++] =
          ((literals < 15 ? literals : 15) << 4) | (match < 15 ? match : 15);
      length(literals);
      target.setRange(out, out + literals, source, literalFrom * 4);
      out += literals;
      target[out++] = (back * 4) & 0xFF;
      target[out++] = (back * 4) >> 8;
      length(match);
      literalFrom = at = end;
    }

    final literals = source.length - literalFrom * 4;
    target[out++] = (literals < 15 ? literals : 15) << 4;
    length(literals);
    target.setRange(out, out + literals, source, literalFrom * 4);
    return out + literals;
  }

  // Below 2^53 throughout, so that it is exact where an int is a double.
  static int _hash(int word) =>
      ((word * 0xC4CEB) & 0xFFFFFFFF) >> (32 - _tableBits);

  /// Unpacks [block] into a list of exactly [length] bytes. Throws a
  /// [FormatException] when it is damaged or holds another number of them.
  static Uint8List unpack(Uint8List block, int length) {
    final target = Uint8List(length);
    var at = 0;
    var out = 0;

    int next() => at < block.length ? block[at++] : throw _damaged(block);
    int run(int short) {
      var value = short;
      if (short < 15) return value;
      for (var more = 255; more == 255;) {
        value += more = next();
      }
      return value;
    }

    while (true) {
      final token = next();
      final literals = run(token >> 4);
      if (at + literals > block.length || out + literals > length) {
        throw _damaged(block);
      }
      target.setRange(out, out + literals, block, at);
      at += literals;
      out += literals;
      // Only the last sequence ends with its literals.
      if (at == block.length) break;

      final back = next() | next() << 8;
      final match = run(token & 15) + 4;
      if (back == 0 || back > out || out + match > length) {
        throw _damaged(block);
      }
      // One by one: a match may run into what it writes.
      for (final end = out + match; out < end; out++) {
        target[out] = target[out - back];
      }
    }
    if (out != length) throw _damaged(block);
    return target;
  }

  static FormatException _damaged(Uint8List block) =>
      FormatException('A damaged block of ${block.length} bytes.');
}
