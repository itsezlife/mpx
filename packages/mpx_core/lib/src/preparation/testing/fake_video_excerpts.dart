import 'dart:async';

import 'package:mpx_core/src/edit/video_part.dart';
import 'package:mpx_core/src/preparation/media_preparation.dart';
import 'package:mpx_core/src/preparation/preparation_edits.dart';
import 'package:mpx_core/src/preparation/video_excerpts.dart';

/// A [VideoExcerpts] a test scripts by hand: nothing is made until the test
/// calls [FakeVideoExcerpt.complete] or [FakeVideoExcerpt.fail].
final class FakeVideoExcerpts implements VideoExcerpts {
  /// Every excerpt asked for, oldest first.
  final List<FakeVideoExcerpt> made = [];

  /// The latest one.
  FakeVideoExcerpt get last => made.last;

  /// Those that still run or have a file: what a leak would show.
  List<FakeVideoExcerpt> get held => [
    for (final excerpt in made)
      if (excerpt.isHeld) excerpt,
  ];

  @override
  FakeVideoExcerpt make(
    String path, {
    required PreparationEdits edits,
    required VideoTrim range,
  }) {
    final excerpt = FakeVideoExcerpt._(made.length, path, edits, range);
    made.add(excerpt);
    return excerpt;
  }
}

/// One excerpt of a [FakeVideoExcerpts], driven by the test.
final class FakeVideoExcerpt implements VideoExcerpt {
  FakeVideoExcerpt._(this._number, this.source, this.edits, this.range) {
    _file.future.ignore();
  }

  final int _number;

  /// The video it was asked of.
  final String source;

  /// The edits it was asked with.
  final PreparationEdits edits;

  /// The range it was asked for.
  final VideoTrim range;

  final Completer<String> _file = Completer();
  bool _hasFailed = false;
  bool _isReleased = false;

  /// Whether [release] was called.
  bool get isReleased => _isReleased;

  /// Whether it runs or has a file.
  bool get isHeld => !_isReleased && !_hasFailed;

  /// Whether nothing came of it yet.
  bool get isRunning => !_file.isCompleted;

  @override
  Future<String> get file => _file.future;

  /// Its file is made: `/excerpts/<number>.mp4`. Ignored once it ended.
  void complete() {
    if (isRunning) _file.complete('/excerpts/$_number.mp4');
  }

  /// It fails with [error], by default as one that cannot be read. Ignored
  /// once it ended.
  void fail([
    PreparationException error = const PreparationFailed('unreadable'),
  ]) {
    if (!isRunning) return;
    _hasFailed = true;
    _file.completeError(error);
  }

  @override
  Future<void> release() async {
    if (_isReleased) return;
    fail(const PreparationCancelled());
    _isReleased = true;
  }
}
