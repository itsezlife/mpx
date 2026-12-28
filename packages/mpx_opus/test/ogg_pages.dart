import 'dart:typed_data';

/// One page of an Ogg file, read without the library under test.
final class OggPage {
  const OggPage({
    required this.flags,
    required this.granule,
    required this.serial,
    required this.sequence,
    required this.packets,
  });

  static const int continued = 1;
  static const int first = 2;
  static const int last = 4;

  final int flags;
  final int granule;
  final int serial;
  final int sequence;

  /// The packets that end in it. The files here have none that spans pages.
  final List<Uint8List> packets;

  /// Every page of [file]; throws a [FormatException] where one is damaged.
  static List<OggPage> read(Uint8List file) {
    final data = ByteData.sublistView(file);
    final pages = <OggPage>[];
    for (var at = 0; at < file.length;) {
      if (String.fromCharCodes(file, at, at + 4) != 'OggS' ||
          file[at + 4] != 0) {
        throw FormatException('No page', file, at);
      }
      final segments = file[at + 26];
      final head = at + 27 + segments;
      final packets = <Uint8List>[];
      var start = head;
      var end = head;
      for (var i = 0; i < segments; i++) {
        final size = file[at + 27 + i];
        end += size;
        if (size == 255) continue;
        packets.add(Uint8List.sublistView(file, start, end));
        start = end;
      }
      if (start != end) throw FormatException('A split packet', file, at);
      if (data.getUint32(at + 22, Endian.little) != _checksum(file, at, end)) {
        throw FormatException('A wrong checksum', file, at);
      }
      pages.add(
        OggPage(
          flags: file[at + 5],
          granule: data.getInt64(at + 6, Endian.little),
          serial: data.getUint32(at + 14, Endian.little),
          sequence: data.getUint32(at + 18, Endian.little),
          packets: packets,
        ),
      );
      at = end;
    }
    return pages;
  }

  /// The file these [pages] make, for what no writer here makes.
  static Uint8List write(Iterable<OggPage> pages) {
    final file = BytesBuilder();
    for (final page in pages) {
      final segments = [
        for (final packet in page.packets) ...[
          ...List.filled(packet.length ~/ 255, 255),
          packet.length % 255,
        ],
      ];
      final bytes = Uint8List.fromList([
        ...'OggS'.codeUnits,
        0,
        page.flags,
        ...Uint8List(20),
        segments.length,
        ...segments,
        for (final packet in page.packets) ...packet,
      ]);
      final data = ByteData.sublistView(bytes)
        ..setInt64(6, page.granule, Endian.little)
        ..setUint32(14, page.serial, Endian.little)
        ..setUint32(18, page.sequence, Endian.little);
      data.setUint32(22, _checksum(bytes, 0, bytes.length), Endian.little);
      file.add(bytes);
    }
    return file.takeBytes();
  }

  /// This page with other values.
  OggPage copyWith({
    int? flags,
    int? granule,
    int? serial,
    int? sequence,
    List<Uint8List>? packets,
  }) => OggPage(
    flags: flags ?? this.flags,
    granule: granule ?? this.granule,
    serial: serial ?? this.serial,
    sequence: sequence ?? this.sequence,
    packets: packets ?? this.packets,
  );

  // The page's CRC-32 (polynomial 04c11db7), its own four bytes as zeros.
  static int _checksum(Uint8List file, int start, int end) {
    var crc = 0;
    for (var at = start; at < end; at++) {
      final isOwn = at >= start + 22 && at < start + 26;
      crc ^= (isOwn ? 0 : file[at]) << 24;
      for (var bit = 0; bit < 8; bit++) {
        crc = crc & 0x80000000 != 0 ? crc << 1 ^ 0x04c11db7 : crc << 1;
      }
      crc &= 0xFFFFFFFF;
    }
    return crc;
  }
}
