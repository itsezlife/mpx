import 'dart:async';
import 'dart:collection';

import 'package:mpx_capture/src/diagnostics/preparation_op.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_capture/src/prepare/preparation_codec.dart';
import 'package:mpx_capture/src/prepare/preparation_policy.dart';
import 'package:mpx_capture/src/prepare/prepared_files_io.dart'
    if (dart.library.js_interop) 'package:mpx_capture/src/prepare/prepared_files_web.dart'
    as files;
import 'package:mpx_capture/src/transcode/transcode_plan.dart';
import 'package:mpx_capture/src/transcode/transcoder.dart';
import 'package:mpx_core/mpx_core.dart';

/// One item being prepared: progress, the result and a way to stop it.
///
/// [progress] is a broadcast stream of fractions from 0 to 1 that closes
/// when [result] settles; [result] fails with a `CaptureException`:
/// `CaptureCancelled` after [cancel], `CaptureFailed` otherwise.
final class PreparationJob {
  PreparationJob._() {
    _result.future.ignore();
  }

  final StreamController<double> _progress = StreamController<double>.broadcast(
    sync: true,
  );
  final Completer<PreparedMedia> _result = Completer<PreparedMedia>();
  double _latest = 0;
  bool _cancelled = false;
  CaptureJob? _compression;
  Future<void> Function()? _onCancel;
  void Function(double fraction)? _onProgress;
  void Function(PreparedMedia? media, CaptureException? error)? _onSettled;

  /// Progress, from 0 to 1.
  Stream<double> get progress => _progress.stream;

  /// The last progress reported.
  double get latest => _latest;

  /// The prepared item.
  Future<PreparedMedia> get result => _result.future;

  /// Whether [result] has settled.
  bool get isDone => _result.isCompleted;

  /// Stops the item and deletes what it wrote; [result] fails with
  /// `CaptureCancelled`. Idempotent; a no-op once settled.
  Future<void> cancel() async {
    if (isDone || _cancelled) return;
    _cancelled = true;
    try {
      await _compression?.cancel();
      await _onCancel?.call();
    } finally {
      _fail(const CaptureCancelled());
    }
  }

  void _report(double fraction) {
    if (isDone || fraction <= _latest) return;
    _latest = fraction.clamp(0, 1);
    _progress.add(_latest);
    _onProgress?.call(_latest);
  }

  void _complete(PreparedMedia media) {
    if (isDone) return;
    _report(1);
    _result.complete(media);
    _onSettled?.call(media, null);
    unawaited(_progress.close());
  }

  void _fail(CaptureException error, [StackTrace? stackTrace]) {
    if (isDone) return;
    _result.completeError(error, stackTrace);
    _onSettled?.call(null, error);
    unawaited(_progress.close());
  }
}

/// Prepares picked items for upload with one call each, by a
/// [PreparationPolicy]: stills scaled and encoded, videos compressed or
/// passed through, thumbnails and facts read.
///
/// Items run [PreparationPolicy.concurrency] at a time (two for every
/// built-in policy) and videos [PreparationPolicy.videoConcurrency] at a
/// time (one), a video holding a slot of each; later ones queue in call
/// order, a video waiting for its slot letting the items behind it by. The work runs off the
/// UI isolate, in the platform codecs. Written files land in
/// [outputDirectory]; the host deletes them once uploaded.
final class MediaPreparer {
  /// Creates a preparer over [codec] and [transcoder] that writes into
  /// [outputDirectory], made when it is not there.
  MediaPreparer({
    required this.codec,
    required this.transcoder,
    required this.outputDirectory,
  });

  /// Reads stills and draws posters.
  final PreparationCodec codec;

  /// Probes and compresses videos.
  final Transcoder transcoder;

  /// Where written files land. Each item makes it (and its parents) when
  /// it is missing, before it writes: a host may name a cache subfolder it
  /// never made, and the platform may empty a cache folder while the app
  /// runs. A platform encoder does not make it (ImageIO and
  /// `FileOutputStream` fail on a missing folder), and that failure read as
  /// an unreadable source.
  final String outputDirectory;

  final Queue<_Pending> _queue = Queue();
  int _running = 0;
  int _runningVideos = 0;
  int _count = 0;
  int _written = 0;

  /// Starts preparing [input] as [intent] says, by [policy].
  ///
  /// A photo whose edits have an `EditMotion` with a picture becomes a short
  /// video without sound, prepared as one: it waits for a video's slot, and
  /// its result says [PreparedKind.video].
  ///
  /// The edits of a video are applied by [transcoder], in the same pass that
  /// compresses it; the thumbnail is made from `PreparationEdits.still`, or
  /// of the result without one. Edits it cannot apply,
  /// and those of anything but a video (an edited still is a file of its own
  /// by then), fail with the code [PreparationFailed.unsupportedEdits], and
  /// edits with a file that is gone with [PreparationFailed.missingFile].
  ///
  /// With [thumbnailFile] a thumbnail the preparer made is also written as
  /// a file in [outputDirectory] and named by `PreparedMedia.thumbnailPath`
  /// (the host deletes it with the output; cancel and failure delete it).
  PreparationJob prepare(
    PreparationInput input,
    PreparationIntent intent,
    PreparationPolicy policy, {
    bool thumbnailFile = false,
  }) {
    final job = PreparationJob._();
    final pending = _Pending(
      input,
      intent,
      policy,
      job,
      number: _count++,
      thumbnailFile: thumbnailFile,
    );
    job._onCancel = () async => _queue.remove(pending);
    job._onProgress = (fraction) => _emit(
      MpxEventLevel.trace,
      PreparationOp.progress,
      pending,
      {'fraction': fraction},
    );
    job._onSettled = (media, error) => _settled(pending, media, error);
    _emit(MpxEventLevel.debug, PreparationOp.queued, pending, {
      if (pending.isVideo)
        'waitingForVideoSlot': _runningVideos >= policy.videoConcurrency,
    });
    _queue.add(pending);
    _pump();
    return job;
  }

  void _pump() {
    for (final next in _queue.toList()) {
      if (_running >= next.policy.concurrency) continue;
      if (next.isVideo && _runningVideos >= next.policy.videoConcurrency) {
        continue;
      }
      _queue.remove(next);
      _running++;
      if (next.isVideo) _runningVideos++;
      unawaited(
        _run(next).whenComplete(() {
          _running--;
          if (next.isVideo) _runningVideos--;
          _pump();
        }),
      );
    }
  }

  void _emit(
    MpxEventLevel level,
    PreparationOp op,
    _Pending item, [
    Map<String, Object> fields = const {},
    Object? error,
    StackTrace? stackTrace,
  ]) => MpxDiagnostics.current.emit(
    level,
    op,
    fields: () => {'n': item.number, 'kind': item.kind, ...fields},
    error: error,
    stackTrace: stackTrace,
  );

  void _settled(_Pending item, PreparedMedia? media, CaptureException? error) {
    final ms = item.age.inMilliseconds;
    switch ((media, error)) {
      case (final media?, _):
        _emit(MpxEventLevel.info, PreparationOp.finished, item, {
          'bytes': media.byteSize,
          'ms': ms,
          'original': media.isOriginal,
        });
      case (_, CaptureCancelled()):
        _emit(MpxEventLevel.info, PreparationOp.cancelled, item, {'ms': ms});
      default:
        // The error itself stays out: its message may name the input's
        // path. The code says what went wrong; the host gets the error.
        _emit(MpxEventLevel.error, PreparationOp.failed, item, {
          'code': error?.failureCode ?? 'failed',
          'ms': ms,
        });
    }
  }

  // One preparation, from its start to its settling, as one trace section
  // (`mpx.preparation.started`), named by the op that opens it.
  Future<void> _run(_Pending item) =>
      MpxTrace.async(PreparationOp.started, () => _prepare(item));

  Future<void> _prepare(_Pending item) async {
    final job = item.job;
    if (job.isDone) return;
    final written = <String>[];
    _emit(MpxEventLevel.debug, PreparationOp.started, item, {
      'waitedMs': item.age.inMilliseconds,
    });
    try {
      if (item.input.edits case final edits?) _checkEdits(item, edits);
      await files.$ensureDirectory(outputDirectory);
      final media = switch (item.intent) {
        PreparationIntent$Photo() when item.isVideo => await _video(
          item,
          null,
          written,
        ),
        PreparationIntent$Photo(:final highQuality) => await _photo(
          item,
          highQuality,
          written,
        ),
        PreparationIntent$Video(:final preset) => await _video(
          item,
          preset,
          written,
        ),
        PreparationIntent$File() => await _file(item),
      };
      if (job._cancelled) {
        _delete(written);
        return;
      }
      job._complete(_withThumbnailFile(item, media, written));
    } on CaptureException catch (error, stackTrace) {
      _delete(written);
      job._fail(error, stackTrace);
    } on Object catch (error, stackTrace) {
      _delete(written);
      // By its type only: the text of an error from elsewhere (a file
      // system error) names the path it failed on.
      job._fail(CaptureFailed('${error.runtimeType}'), stackTrace);
    }
  }

  // Without this the original would go out as if it had not been edited.
  static void _checkEdits(_Pending item, PreparationEdits edits) {
    if (!item.isVideo) {
      throw const CaptureFailed(
        'only the edits of a video are applied here',
        code: PreparationFailed.unsupportedEdits,
      );
    }
    // Its still is missed by the thumbnail alone, which does without.
    final still = switch (edits.still) {
      final still? => edits.pathOf(still),
      null => null,
    };
    if (!edits.files.every((path) => path == still || files.$exists(path))) {
      throw const CaptureFailed(
        'a file of the edits is gone',
        code: PreparationFailed.missingFile,
      );
    }
  }

  // The thumbnail as a file beside the outputs, when the item asked for it.
  PreparedMedia _withThumbnailFile(
    _Pending item,
    PreparedMedia media,
    List<String> written,
  ) {
    final bytes = media.thumbnail;
    if (!item.thumbnailFile || bytes == null) return media;
    final path = _nextOutput('jpg');
    if (!files.$write(path, bytes)) return media;
    written.add(path);
    return PreparedMedia(
      kind: media.kind,
      path: media.path,
      isOriginal: media.isOriginal,
      byteSize: media.byteSize,
      mimeType: media.mimeType,
      dimensions: media.dimensions,
      duration: media.duration,
      thumbnailPath: path,
      thumbnail: bytes,
      thumbnailDimensions: media.thumbnailDimensions,
      hasAudio: media.hasAudio,
      animated: media.animated,
      bytes: media.bytes,
    );
  }

  // --- Photo ---

  Future<PreparedMedia> _photo(
    _Pending item,
    bool highQuality,
    List<String> written,
  ) async {
    final path = item.input.path;
    final source = await codec.probeStill(path);
    item.job._report(0.1);
    final thumbnail = await _stillThumbnail(item, path);
    final plan = item.policy.planStill(source, highQuality: highQuality);
    switch (plan) {
      case StillPlan$Keep():
        return PreparedMedia(
          kind: PreparedKind.photo,
          path: path,
          isOriginal: true,
          byteSize: source.byteSize,
          mimeType: source.mimeType ?? item.input.mimeType,
          dimensions: source.dimensions,
          thumbnail: thumbnail?.bytes,
          thumbnailDimensions: thumbnail?.dimensions,
          animated: source.animated,
        );
      case StillPlan$Encode():
        final output = _nextOutput('jpg');
        written.add(output);
        var current = plan;
        var encoded = await _encode(path, current, output);
        for (
          var again = item.policy.retryStill(
            current,
            resultBytes: encoded.byteSize,
          );
          again != null && !item.job._cancelled;
          again = item.policy.retryStill(current, resultBytes: encoded.byteSize)
        ) {
          current = again;
          encoded = await _encode(path, current, output);
        }
        return PreparedMedia(
          kind: PreparedKind.photo,
          path: output,
          isOriginal: false,
          byteSize: encoded.byteSize,
          mimeType: 'image/jpeg',
          dimensions: encoded.dimensions,
          thumbnail: thumbnail?.bytes,
          thumbnailDimensions: thumbnail?.dimensions,
          bytes: encoded.bytes,
        );
    }
  }

  Future<EncodedStill> _encode(
    String path,
    StillPlan$Encode plan,
    String output,
  ) => codec.encodeStill(
    path,
    maxSide: plan.size.width > plan.size.height
        ? plan.size.width
        : plan.size.height,
    quality: plan.quality,
    progressive: plan.progressive,
    outputPath: output,
  );

  // A thumbnail is a nicety: an item whose thumbnail fails still goes.
  Future<EncodedStill?> _stillThumbnail(_Pending item, String path) async {
    final spec = item.policy.thumbnail;
    try {
      return await codec.encodeStill(
        path,
        maxSide: spec.side,
        quality: spec.quality,
      );
    } on CaptureException {
      return null;
    }
  }

  // What stands for the video at [path]: the still of its edits, else its
  // first frame.
  Future<EncodedStill?> _poster(_Pending item, String path) async {
    final edits = item.input.edits;
    if (edits?.still case final still?) {
      final made = await _stillThumbnail(item, edits!.pathOf(still));
      if (made != null) return made;
    }
    try {
      return await codec.videoThumbnail(path, item.policy.thumbnail);
    } on CaptureException {
      return null;
    }
  }

  // --- Video ---

  Future<PreparedMedia> _video(
    _Pending item,
    CompressionPreset? preset,
    List<String> written,
  ) async {
    final path = item.input.path;
    final edits = item.input.edits;
    final source =
        edits?.motion?.picture?.video ?? await transcoder.probe(path);
    final plan = TranscodePlan.of(source, preset: preset, edits: edits);
    // The poster of an edited video shows the edits, so it waits for them.
    var poster = plan.isEdited ? null : await _poster(item, path);
    item.job._report(0.05);
    if (!plan.isEdited && (edits?.settings.videoStep ?? preset) == null) {
      return PreparedMedia(
        kind: PreparedKind.video,
        path: path,
        isOriginal: true,
        byteSize: item.input.byteSize ?? await files.$lengthOf(path),
        mimeType: item.input.mimeType ?? 'video/mp4',
        dimensions: source.dimensions,
        duration: source.duration,
        thumbnail: poster?.bytes,
        thumbnailDimensions: poster?.dimensions,
        hasAudio: source.hasAudio,
        animated: !source.hasAudio,
      );
    }
    final output = _nextOutput('mp4');
    written.add(output);
    final compression = transcoder.compress(
      TranscodeRequest(
        sourcePath: path,
        outputPath: output,
        preset: preset,
        edits: edits,
      ),
    );
    item.job._compression = compression;
    if (item.job._cancelled) await compression.cancel();
    final subscription = compression.progress.listen(
      (progress) => item.job._report(0.05 + progress.fraction * 0.94),
    );
    try {
      final result = await compression.output;
      if (plan.isEdited) poster = await _poster(item, result.path);
      final hasAudio = source.hasAudio && !plan.muted;
      return PreparedMedia(
        kind: PreparedKind.video,
        path: result.path,
        isOriginal: false,
        byteSize: result.size,
        mimeType: 'video/mp4',
        dimensions: result.dimensions,
        duration: result.duration,
        thumbnail: poster?.bytes,
        thumbnailDimensions: poster?.dimensions,
        hasAudio: hasAudio,
        animated: !hasAudio,
      );
    } finally {
      await subscription.cancel();
    }
  }

  // --- File ---

  Future<PreparedMedia> _file(_Pending item) async {
    final path = item.input.path;
    final byteSize = item.input.byteSize ?? await files.$lengthOf(path);
    StillSource? still;
    try {
      still = await codec.probeStill(path);
    } on CaptureException {
      still = null;
    }
    if (still != null) {
      final thumbnail = await _stillThumbnail(item, path);
      return PreparedMedia(
        kind: PreparedKind.file,
        path: path,
        isOriginal: true,
        byteSize: still.byteSize,
        mimeType: item.input.mimeType ?? still.mimeType,
        dimensions: still.dimensions,
        thumbnail: thumbnail?.bytes,
        thumbnailDimensions: thumbnail?.dimensions,
        animated: still.animated,
      );
    }
    SourceVideo? video;
    try {
      video = await transcoder.probe(path);
    } on CaptureException {
      video = null;
    }
    final poster = video == null ? null : await _poster(item, path);
    return PreparedMedia(
      kind: PreparedKind.file,
      path: path,
      isOriginal: true,
      byteSize: byteSize,
      mimeType: item.input.mimeType,
      dimensions: video?.dimensions,
      duration: video?.duration,
      thumbnail: poster?.bytes,
      thumbnailDimensions: poster?.dimensions,
      hasAudio: video?.hasAudio ?? false,
    );
  }

  // --- Files ---

  String _nextOutput(String extension) =>
      '$outputDirectory/prepared-${DateTime.now().microsecondsSinceEpoch}-'
      '${_written++}.$extension';

  static void _delete(List<String> paths) {
    paths.forEach(files.$delete);
  }
}

final class _Pending {
  _Pending(
    this.input,
    this.intent,
    this.policy,
    this.job, {
    required this.number,
    required this.thumbnailFile,
  });

  final int number;
  final bool thumbnailFile;
  final Stopwatch _age = Stopwatch()..start();

  Duration get age => _age.elapsed;

  // Whether it goes through the transcoder: a photo that something moves over
  // becomes a video.
  bool get isVideo => switch (intent) {
    PreparationIntent$Video() => true,
    PreparationIntent$Photo() => input.edits?.motion?.picture != null,
    PreparationIntent$File() => false,
  };
  String get kind => switch (intent) {
    PreparationIntent$Photo() => 'photo',
    PreparationIntent$Video() => 'video',
    PreparationIntent$File() => 'file',
  };

  final PreparationInput input;
  final PreparationIntent intent;
  final PreparationPolicy policy;
  final PreparationJob job;
}
