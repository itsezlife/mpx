import 'dart:async';

import 'package:mpx_capture/src/job/capture_job.dart';

/// Keeps excerpts out of the way of exports, for everything that shares one
/// encoder.
///
/// An export stops every excerpt that runs, and an excerpt does not start
/// while an export runs or waits.
final class TranscodeTurns {
  /// Turns nobody has yet.
  TranscodeTurns();

  /// The code of a [CaptureFailed] for an excerpt that came during an export.
  static const String busy = 'busy';

  final Set<CaptureJob> _exports = {};
  final Set<CaptureJob> _excerpts = {};

  /// Takes [job] in until it settles. False when it may not start: it has
  /// failed as [busy] then.
  bool enter(CaptureJob job, {required bool isExcerpt}) {
    if (isExcerpt && _exports.isNotEmpty) {
      job.fail(const CaptureFailed('an export is running', code: busy));
      return false;
    }
    if (!isExcerpt) {
      for (final excerpt in _excerpts.toList()) {
        unawaited(excerpt.cancel());
      }
    }
    final jobs = isExcerpt ? _excerpts : _exports;
    jobs.add(job);
    job.output
        .then<void>((_) {}, onError: (Object _) {})
        .whenComplete(() => jobs.remove(job))
        .ignore();
    return true;
  }
}
