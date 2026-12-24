import 'dart:convert';
import 'dart:typed_data';

import 'package:mpx_core/mpx_core.dart';

/// Reads what the native side answers to a `segment` call for a still of
/// [size].
///
/// The answer is a list with one map a subject: `left`, `top`, `width` and
/// `height` in the still's pixels, and `coverage`, one byte a pixel of those
/// bounds. Anything else throws a [FormatException] that names the field.
final class SegmentationAnswerDecoder
    extends Converter<Object?, SegmentedStill> {
  /// Creates the decoder for a still of [size].
  const SegmentationAnswerDecoder(this.size);

  /// The size of the still that was sent.
  final MediaDimensions size;

  @override
  SegmentedStill convert(Object? input) {
    if (input is! List<Object?>) throw _malformed('instances');
    final instances = [
      for (final subject in input)
        subject is Map<Object?, Object?>
            ? _instance(subject)
            : throw _malformed('instances'),
    ];
    for (final SegmentedInstance(:left, :top, size: bounds) in instances) {
      if (left + bounds.width > size.width ||
          top + bounds.height > size.height) {
        throw _malformed('instances');
      }
    }
    return SegmentedStill(size: size, instances: instances);
  }

  SegmentedInstance _instance(Map<Object?, Object?> subject) {
    final width = _int(subject, _Key.width, least: 1);
    final height = _int(subject, _Key.height, least: 1);
    final coverage = subject[_Key.coverage];
    if (coverage is! Uint8List || coverage.length != width * height) {
      throw _malformed(_Key.coverage);
    }
    return SegmentedInstance(
      left: _int(subject, _Key.left),
      top: _int(subject, _Key.top),
      size: MediaDimensions(width, height),
      coverage: coverage,
    );
  }

  static int _int(Map<Object?, Object?> subject, String key, {int least = 0}) =>
      switch (subject[key]) {
        final int value when value >= least => value,
        _ => throw _malformed(key),
      };

  static FormatException _malformed(String field) =>
      FormatException('Segmentation answer: bad $field');
}

abstract final class _Key {
  static const left = 'left';
  static const top = 'top';
  static const width = 'width';
  static const height = 'height';
  static const coverage = 'coverage';
}
