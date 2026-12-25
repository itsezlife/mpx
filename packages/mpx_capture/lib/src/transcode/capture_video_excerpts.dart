import 'dart:async';

import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_capture/src/prepare/prepared_files_io.dart'
    if (dart.library.js_interop) 'package:mpx_capture/src/prepare/prepared_files_web.dart'
    as files;
import 'package:mpx_capture/src/transcode/transcoder.dart';
import 'package:mpx_core/mpx_core.dart';

/// `mpx_core`'s [VideoExcerpts] over a [Transcoder]: the same plan as the
/// export's, for a range of it.
///
/// Give it the transcoder the exports run on, which lets them go first. Meets
/// `VideoExcerptsContract`.
final class CaptureVideoExcerpts implements VideoExcerpts {
  /// Makes excerpts with [transcoder] as files in [outputDirectory].
  CaptureVideoExcerpts({
    required this.transcoder,
    required this.outputDirectory,
  });

  /// What encodes them.
  final Transcoder transcoder;

  /// Where their files are until they are released; made when it is not there.
  /// A folder of the cache, for what is there when the app is killed.
  final String outputDirectory;

  // Apart from the files of an earlier run, and of another instance.
  static final int _run = DateTime.now().microsecondsSinceEpoch;
  static int _count = 0;

  @override
  VideoExcerpt make(
    String path, {
    required PreparationEdits edits,
    required VideoTrim range,
  }) => _Excerpt(
    this,
    TranscodeRequest(
      sourcePath: path,
      outputPath: '$outputDirectory/excerpt-$_run-${_count++}.mp4',
      preset: null,
      edits: edits,
      excerpt: range,
    ),
  );
}

final class _Excerpt implements VideoExcerpt {
  _Excerpt(this._owner, this._request) {
    _file.future.ignore();
    unawaited(_run());
  }

  final CaptureVideoExcerpts _owner;
  final TranscodeRequest _request;
  final Completer<String> _file = Completer();
  CaptureJob? _job;
  Future<void>? _released;

  @override
  Future<String> get file => _file.future;

  Future<void> _run() async {
    try {
      await files.$ensureDirectory(_owner.outputDirectory);
      if (_released != null) return;
      final output = await (_job = _owner.transcoder.compress(_request)).output;
      if (!_file.isCompleted) _file.complete(output.path);
    } on Object catch (error, stackTrace) {
      if (_file.isCompleted) return;
      _file.completeError(switch (error) {
        CaptureCancelled() => const PreparationCancelled(),
        final CaptureException error => PreparationFailed(
          error.failureCode,
          cause: error,
        ),
        _ => PreparationFailed('failed', cause: error),
      }, stackTrace);
    }
  }

  @override
  Future<void> release() => _released ??= _release();

  Future<void> _release() async {
    if (!_file.isCompleted) _file.completeError(const PreparationCancelled());
    try {
      await _job?.cancel();
    } on CaptureException {
      // It is over all the same.
    } finally {
      files.$delete(_request.outputPath);
    }
  }
}
