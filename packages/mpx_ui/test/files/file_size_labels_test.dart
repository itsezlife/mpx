import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_ui/mpx_ui.dart';

void main() {
  test('a size in the largest unit that holds it', () {
    const labels = FileSizeLabels(
      bytes: 'B',
      kilobytes: 'KB',
      megabytes: 'MB',
      gigabytes: 'GB',
    );
    for (final (bytes, text) in const [
      (0, '0 B'),
      (1, '1 B'),
      (1023, '1023 B'),
      (1024, '1.0 KB'),
      (1536, '1.5 KB'),
      (1047552, '1023.0 KB'),
      // Never "1024.0" of a unit: it goes up instead.
      (1048575, '1.0 MB'),
      (1048576, '1.0 MB'),
      (5452595, '5.2 MB'),
      (1073741823, '1.00 GB'),
      (1073741824, '1.00 GB'),
      (2684354560, '2.50 GB'),
      (1099511627776, '1024.00 GB'),
    ]) {
      expect(labels.format(bytes), text, reason: '$bytes');
    }
  });

  test('units and the decimal mark are the host\'s', () {
    const labels = FileSizeLabels(
      bytes: 'Б',
      kilobytes: 'КБ',
      megabytes: 'МБ',
      gigabytes: 'ГБ',
      decimalMark: ',',
    );
    expect(labels.format(12), '12 Б');
    expect(labels.format(1536), '1,5 КБ');
    expect(labels.format(2684354560), '2,50 ГБ');
  });
}
