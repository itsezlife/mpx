import 'package:flutter/foundation.dart';

/// The host's words for a file's size: the units and the decimal mark.
@immutable
final class FileSizeLabels {
  /// Creates labels.
  const FileSizeLabels({
    required this.bytes,
    required this.kilobytes,
    required this.megabytes,
    required this.gigabytes,
    this.decimalMark = '.',
  });

  /// The unit below a kilobyte ("B").
  final String bytes;

  /// 1024 bytes ("KB").
  final String kilobytes;

  /// 1024 kilobytes ("MB").
  final String megabytes;

  /// 1024 megabytes ("GB"), the largest unit.
  final String gigabytes;

  /// Between the whole part and the fraction.
  final String decimalMark;

  static const int _step = 1024;

  /// [size] bytes in the largest unit that holds it: bytes whole, kilobytes
  /// and megabytes to one place, gigabytes to two (`512 B`, `1.5 KB`,
  /// `2.50 GB`). A size that would round up to 1024 of a unit is one of the
  /// next.
  String format(int size) {
    if (size < _step) return '$size $bytes';
    final kilo = size / _step;
    if (_tenths(kilo) < _step) return '${_number(kilo, 1)} $kilobytes';
    final mega = kilo / _step;
    if (_tenths(mega) < _step) return '${_number(mega, 1)} $megabytes';
    return '${_number(mega / _step, 2)} $gigabytes';
  }

  static double _tenths(double value) => (value * 10).round() / 10;

  String _number(double value, int places) =>
      value.toStringAsFixed(places).replaceFirst('.', decimalMark);
}
