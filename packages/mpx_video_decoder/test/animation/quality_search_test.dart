import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_video_decoder/src/animation/quality_search.dart';

const _limit = 255 * 1024;

void main() {
  // The bytes at qualities 10, 20, 35, 50 and 63 of real pictures, measured
  // with the encoder: a plain sticker, a large one, a busy scene, three at
  // once, a photo with one on it, footage.
  const pictures = {
    'plain': [492495, 326459, 185959, 102495, 48430],
    'large': [1298740, 816387, 435753, 218185, 83435],
    'busy': [1920041, 1238123, 659958, 335844, 139129],
    'three': [1364810, 901130, 478505, 230101, 87982],
    'photo': [655976, 414189, 200470, 91952, 36031],
    'footage': [932736, 566287, 154607, 49767, 17874],
  };
  const qualities = [10, 20, 35, 50, 63];

  // Between two measured qualities, evenly in the logarithm.
  int bytesAt(List<int> sizes, int quality) {
    var at = 0;
    while (at < qualities.length - 2 && quality > qualities[at + 1]) {
      at++;
    }
    final part =
        (quality - qualities[at]) / (qualities[at + 1] - qualities[at]);
    return math
        .exp(math.log(sizes[at]) * (1 - part) + math.log(sizes[at + 1]) * part)
        .round();
  }

  List<int> run(QualitySearch search, int Function(int quality) sizeOf) {
    final asked = <int>[];
    for (var next = search.next; next != null; next = search.next) {
      asked.add(next);
      search.tried(next, sizeOf(next));
    }
    return asked;
  }

  for (final MapEntry(key: name, value: sizes) in pictures.entries) {
    test('$name: the file fills the limit, within three attempts', () {
      final search = QualitySearch(_limit);
      final asked = run(search, (quality) => bytesAt(sizes, quality));
      expect(asked.length, lessThanOrEqualTo(3), reason: '$asked');
      expect(
        bytesAt(sizes, search.best!) / _limit,
        inInclusiveRange(0.85, 1),
        reason: '$asked',
      );
    });
  }

  test('a picture that is small anyway is not made better than one sees', () {
    final search = QualitySearch(_limit);
    final asked = run(search, (quality) => 20000 - quality);
    expect(search.best, QualitySearch.finest);
    expect(asked, hasLength(2));
  });

  test('one that is too large at every quality ends without an answer', () {
    final search = QualitySearch(_limit);
    final asked = run(search, (quality) => 90000000 ~/ (quality + 1));
    expect(search.best, isNull);
    expect(asked.last, QualitySearch.worst);
    expect(asked.length, lessThanOrEqualTo(QualitySearch.maxAttempts));
  });

  test('one that fits at the worst quality only is found', () {
    for (var fitsFrom = 19; fitsFrom <= 63; fitsFrom++) {
      final search = QualitySearch(_limit);
      final asked = run(
        search,
        (quality) => quality >= fitsFrom ? 250000 : 262000,
      );
      expect(search.best, isNotNull, reason: 'from $fitsFrom: $asked');
      expect(search.best, greaterThanOrEqualTo(fitsFrom));
      expect(asked.toSet(), hasLength(asked.length), reason: '$asked');
    }
  });

  test('without a limit there is one attempt', () {
    final search = QualitySearch(null);
    expect(run(search, (_) => 1 << 30), [QualitySearch.finest]);
    expect(search.best, QualitySearch.finest);
  });
}
