import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_video_decoder/src/binding/binding.dart';
import 'package:mpx_video_decoder/src/diagnostics/video_decode_op.dart';
import 'package:mpx_video_decoder/src/engine/video_engine.dart';
import 'package:mpx_video_decoder/src/environment_specific/read_file_bytes.dart'
    as environment_specific;
import 'package:mpx_video_decoder/src/paint/video_animation_paintable.dart';
import 'package:mpx_video_decoder/src/paint/video_still_paintable.dart';
import 'package:mpx_video_decoder/src/playback/video_frame_scheduler.dart';
import 'package:mpx_video_decoder/src/renderer/video_frame_size.dart';

/// Decodes an encoded still image (the thumbnail of a clip) into an image;
/// `MiniThumbnail.decode` by default: a few dozen pixels, blurred once.
typedef VideoImageDecoder = Future<ui.Image> Function(Uint8List bytes);

/// Turns premultiplied BGRA [pixels] of [width] x [height] into an image;
/// `ui.decodeImageFromPixels` as `bgra8888` by default.
typedef VideoPixelUploader =
    Future<ui.Image> Function(Uint8List pixels, int width, int height);

Future<ui.Image> _imageFromPixels(Uint8List pixels, int width, int height) {
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    pixels,
    width,
    height,
    ui.PixelFormat.bgra8888,
    completer.complete,
  );
  return completer.future;
}

/// Why a clip did not decode: the binding refused the file.
///
/// The decode ends with `AssetProgress.fail` carrying this, so a host's
/// diagnostics can tell why. A file this build cannot play
/// ([VideoRejection.unsupported], or [VideoRejection.limitExceeded]: larger
/// than it decodes) fails with a `DecodeFailure.unsupported` whose cause is
/// this instead, so the pipeline tries the kind's fallback
/// decoder (a platform still). The surface keeps its stage either way.
final class VideoDecodeRejected implements Exception {
  /// Creates the error for a file refused for [reason].
  const VideoDecodeRejected(this.reason);

  /// Why, as the binding reported it.
  final VideoRejection reason;

  @override
  String toString() => 'The video was rejected: ${reason.name}';
}

/// The [Decoder] of the video media form: GIFs and WebM / MP4 clips,
/// decoded by a [VideoEngine] and played through a [VideoFrameScheduler].
///
/// | Request | Reports |
/// | --- | --- |
/// | a thumbnail (an ordinary image, not video) | `AssetStage.placeholder`, a still decoded small and blurred (`MiniThumbnail`) |
/// | content, first frame only | `AssetStage.firstFrame`, a still |
/// | content, full | `firstFrame` (a still), then `full` (a [VideoAnimationPaintable], animated tier) |
///
/// ## The size
///
/// Frames are decoded at the display size: the spec's longer side snapped up
/// to a size class of the video pool (64, 128, 256, 384, 512; never above the
/// largest), the clip's aspect kept. The engine scales to an exact size and
/// the aspect is known only after opening, so a clip is opened once at a
/// square of that edge, and again at the fitted size when it is not square
/// (the square one is closed first; the open only builds a scaler, no frame
/// is decoded).
///
/// ## The file
///
/// A file (`FetchedFile`) or a ranged resource (`FetchedRanged`) is opened
/// where it is: the engine reads it at the offsets the demuxer asks for,
/// and its bytes never pass through this isolate. Content in memory
/// (`FetchedBytes`, a test or the web) is handed over as bytes. The content
/// is released once nothing reads it: when the last clip over it closes.
///
/// ## What an entry costs
///
/// The `still` stage reports its `width * height * 4`; the `full` stage that
/// plus the encoded size when the engine holds the file in memory (content
/// handed over as bytes); a file read in place costs nothing more. The decoded frames
/// the scheduler keeps ahead of the clock are not an entry's: they are bounded
/// by the scheduler's cap on advancing clips.
///
/// ## Clips
///
/// An open clip belongs to the decode until a [VideoAnimationPaintable] takes
/// it over; from then on disposing the paintable closes it. A first-frame-only
/// decode, a failure and a cancel close it themselves, and never also hand it
/// to a paintable.
///
/// A host registers the decoder only after its engine is up; see the package
/// README for the recipe.
final class VideoDecoder implements Decoder {
  /// Creates a decoder that decodes with [engine] and plays through
  /// [scheduler].
  ///
  /// [sizeClasses] must be the classes the scheduler's pool was built with
  /// (the default for `VideoFrameAtlas.create`). [decodeImage] and
  /// [uploadPixels] are the two steps that need the engine's image machinery;
  /// tests replace them.
  VideoDecoder({
    required VideoEngine engine,
    required VideoFrameScheduler scheduler,
    List<int> sizeClasses = VideoFrameSize.defaultClasses,
    VideoImageDecoder decodeImage = MiniThumbnail.decode,
    VideoPixelUploader uploadPixels = _imageFromPixels,
    this.rangedLookaheadBytes = 0,
  }) : _engine = engine,
       _scheduler = scheduler,
       _sizeClasses = sizeClasses,
       _decodeImage = decodeImage,
       _uploadPixels = uploadPixels;

  final VideoEngine _engine;
  final VideoFrameScheduler _scheduler;
  final List<int> _sizeClasses;
  final VideoImageDecoder _decodeImage;
  final VideoPixelUploader _uploadPixels;

  /// Bytes past its read position a clip read through a ranged source wants
  /// present before it starts a packet (`VideoRangedSource.lookaheadBytes`);
  /// 0 for the wrapper's default.
  final int rangedLookaheadBytes;

  /// How long a stalled open or first frame waits for its source to say
  /// bytes landed before it tries again anyway.
  static const Duration stallRetry = Duration(milliseconds: 500);

  /// Whether a decode that fails logs a `mpx_video:` line with the media key
  /// and the reason (`debugPrint`, so it reaches the device log). Off by
  /// default: a failed decode keeps its placeholder by design, which leaves
  /// a host diagnosing a device nothing to read without it.
  static bool logFailures = false;

  @override
  AssetTask decode(DecodeRequest request, AssetProgress progress) {
    final task = _VideoDecode(this, request, progress);
    unawaited(task.run());
    return task;
  }
}

/// One decode, from encoded data to the reported stage.
final class _VideoDecode implements AssetTask {
  _VideoDecode(this._owner, this._request, this._progress);

  final VideoDecoder _owner;
  final DecodeRequest _request;
  final AssetProgress _progress;
  bool _cancelled = false;

  @override
  void cancel() => _cancelled = true;

  Future<void> run() async {
    switch (_request.part) {
      case FetchPart.thumbnail:
        await _thumbnail();
      case FetchPart.content:
        await _content();
    }
  }

  /// The thumbnail's bytes: a small image, read whole.
  Future<Uint8List> _thumbnailBytes() => switch (_request.content) {
    FetchedBytes(:final bytes) => Future.value(bytes),
    FetchedFile(:final path) => environment_specific.$readFileBytes(path),
    FetchedRanged() => Future.error(
      UnsupportedError('A thumbnail is an image, not a ranged resource.'),
    ),
  };

  /// Where the engine reads the clip.
  VideoSource get _source => switch (_request.content) {
    FetchedBytes(:final bytes) => VideoSource.bytes(bytes),
    FetchedFile(:final path) => VideoSource.file(path),
    FetchedRanged(:final readerApi, :final key) => VideoSource.ranged(
      readerApi: readerApi,
      key: key,
      lookaheadBytes: _owner.rangedLookaheadBytes,
    ),
  };

  /// The encoded bytes the engine holds in memory for the clip.
  int get _encodedInMemory => switch (_request.content) {
    FetchedBytes(:final bytes) => bytes.length,
    FetchedFile() || FetchedRanged() => 0,
  };

  /// Gives the content back; called once, when nothing reads it any more.
  void _release() => _request.content.release();

  // One line per stage of a content decode, under logFailures: where a clip
  // that never shows stopped.
  void _stage(String what) {
    if (VideoDecoder.logFailures) {
      debugPrint('mpx_video: ${_request.descriptor.key} $what');
    }
  }

  /// Ends the decode with [error], raised at [stage] (a `failed` field).
  void _fail(Object error, StackTrace stackTrace, {required String stage}) {
    if (_cancelled) {
      _stage('cancelled ($error)');
      return;
    }
    if (VideoDecoder.logFailures) {
      debugPrint(
        'mpx_video: ${_request.descriptor.key} (${_request.part.name}) did '
        'not decode: $error',
      );
    }
    _report(error, stage);
    _progress.fail(error, stackTrace, AssetFailureKind.permanent);
  }

  // The binding's verdict is its own op: a refused codec is the common
  // reason a clip never plays on one platform, and the reader must tell it
  // from a decode that broke after the open.
  void _report(Object error, String stage) {
    final key = _request.descriptor.key;
    final (op, fields) = switch (error) {
      DecodeFailure(cause: VideoDecodeRejected(:final reason)) => (
        VideoDecodeOp.rejected,
        () => <String, Object>{'reason': reason.name, 'fallback': true},
      ),
      VideoDecodeRejected(:final reason) => (
        VideoDecodeOp.rejected,
        () => <String, Object>{'reason': reason.name, 'fallback': false},
      ),
      _ => (
        VideoDecodeOp.failed,
        () => <String, Object>{
          'stage': stage,
          'error': MpxEvent.clip(error.runtimeType.toString()),
        },
      ),
    };
    MpxDiagnostics.current.emit(
      MpxEventLevel.warning,
      op,
      mediaKey: key,
      fields: fields,
    );
  }

  Future<void> _thumbnail() async {
    final ui.Image image;
    try {
      final Uint8List bytes;
      try {
        bytes = await _thumbnailBytes();
      } finally {
        _release();
      }
      image = await _owner._decodeImage(bytes);
    } on Object catch (error, stackTrace) {
      _fail(error, stackTrace, stage: 'thumbnail');
      return;
    }
    if (_cancelled) {
      image.dispose();
      return;
    }
    _progress.advance(
      AssetStage.placeholder,
      VideoStillPaintable(image),
      bytes: image.width * image.height * 4,
    );
  }

  Future<void> _content() async {
    final VideoClip clip;
    final Uint8List first;
    _stage('decode $_source');
    var stage = 'open';
    try {
      clip = await _open(_source);
      _stage(
        'opened ${clip.info} at ${clip.width}x${clip.height} as clip '
        '${clip.id}',
      );
      stage = 'firstFrame';
      MpxDiagnostics.current.emit(
        MpxEventLevel.debug,
        VideoDecodeOp.opened,
        mediaKey: _request.descriptor.key,
        fields: () => {
          'width': clip.info.width,
          'height': clip.info.height,
          'alpha': clip.info.hasAlpha,
          'frameWidth': clip.width,
          'frameHeight': clip.height,
        },
      );
      try {
        first = await _firstFrame(clip);
        _stage('first frame');
      } on Object {
        _close(clip);
        rethrow;
      }
    } on Object catch (error, stackTrace) {
      _release();
      _fail(error, stackTrace, stage: stage);
      return;
    }
    // Cancelled while the engine decoded: a clip that arrives now is ours to
    // close, nobody else knows it.
    if (_cancelled) {
      _closeLast(clip);
      return;
    }
    final ui.Image image;
    try {
      image = await _owner._uploadPixels(first, clip.width, clip.height);
    } on Object catch (error, stackTrace) {
      _closeLast(clip);
      _fail(error, stackTrace, stage: 'upload');
      return;
    }
    if (_cancelled) {
      image.dispose();
      _closeLast(clip);
      return;
    }
    // Outside the try above: from here the image and the clip belong to the
    // paintables handed over.
    _stage('still uploaded');
    final frameBytes = clip.frameBytes;
    if (_request.spec.variant == AssetVariant.firstFrame) {
      _closeLast(clip);
      _progress.advance(
        AssetStage.firstFrame,
        VideoStillPaintable(image),
        bytes: frameBytes,
      );
      return;
    }
    // The animation's still is a second reference to the pixels, taken before
    // the first stage goes out: the cache may dispose that one at once.
    final animationStill = image.clone();
    _progress
      ..advance(
        AssetStage.firstFrame,
        VideoStillPaintable(image),
        bytes: frameBytes,
      )
      ..advance(
        AssetStage.full,
        VideoAnimationPaintable(
          key: _LeaseKey(_request.descriptor.key, clip.width, clip.height),
          clip: clip,
          firstFrame: animationStill,
          scheduler: _owner._scheduler,
          onDispose: () => _closeLast(clip),
          landed: switch (_request.content) {
            FetchedRanged(:final landed) => landed,
            _ => null,
          },
          onLeftScreen: switch (_request.content) {
            final FetchedRanged ranged => ranged.pause,
            _ => null,
          },
        ),
        bytes: frameBytes + _encodedInMemory,
        tier: AssetTier.animated,
      );
  }

  /// Opens [source] at the size class the spec snaps to, aspect kept.
  Future<VideoClip> _open(VideoSource source) async {
    final spec = _request.spec;
    final edge = VideoFrameSize.edgeFor(
      math.max(spec.pixelWidth, spec.pixelHeight),
      classes: _owner._sizeClasses,
    );
    final probe = await _openAt(source, edge, edge);
    final fitted = VideoFrameSize.fitting(probe.info, edge);
    if (fitted.width == probe.width && fitted.height == probe.height) {
      return probe;
    }
    _close(probe);
    return _openAt(source, fitted.width, fitted.height);
  }

  Future<VideoClip> _openAt(VideoSource source, int width, int height) async {
    while (true) {
      final opened = await _owner._engine.open(
        source,
        width: width,
        height: height,
      );
      switch (opened) {
        case VideoClipOpened(:final clip):
          return clip;
        case VideoClipRejected(reason: VideoRejection.stalled):
          _stage('stalled before the open');
          await _untilLanded();
        // A codec this build was built without, or a picture larger than
        // it decodes (an 8K recording): another decoder of the kind (the
        // host's fallback, the platform's hardware) may still draw it.
        case VideoClipRejected(
          reason: final reason &&
              (VideoRejection.unsupported || VideoRejection.limitExceeded),
        ):
          throw DecodeFailure.unsupported(VideoDecodeRejected(reason));
        case VideoClipRejected(:final reason):
          throw VideoDecodeRejected(reason);
      }
    }
  }

  Future<Uint8List> _firstFrame(VideoClip clip) async {
    final pixels = Uint8List(clip.frameBytes);
    while (true) {
      final result = await _owner._engine.nextFrame(clip, destination: pixels);
      switch (result.status) {
        case VideoFrameStatus.frame:
          return pixels;
        case VideoFrameStatus.stalled:
          _stage('stalled before the first frame');
          await _untilLanded();
        default:
          throw StateError(
            'The first frame did not decode: ${result.status.name}.',
          );
      }
    }
  }

  /// Waits for bytes of a stalled source: the next landing, or a short
  /// timer when the content tells none. Nothing is held meanwhile on the
  /// engine's side. A cancel ends the wait (the decode then fails, unseen).
  Future<void> _untilLanded() async {
    if (_cancelled) throw StateError('cancelled while stalled');
    final landed = switch (_request.content) {
      FetchedRanged(:final landed?) => landed,
      _ => null,
    };
    // `then` makes it a Future<void> whatever the stream's element type:
    // the timeout's empty value then fits.
    final next = landed?.first.then<void>((_) {}) ?? Future<void>.value();
    await next.timeout(VideoDecoder.stallRetry, onTimeout: () {});
    if (_cancelled) throw StateError('cancelled while stalled');
  }

  /// Closes [clip], the last one over the content, and gives the content
  /// back. The close is sent first: releasing a ranged resource wakes a read
  /// the clip may be blocked in, and the close then runs right after it.
  void _closeLast(VideoClip clip) {
    _close(clip);
    _release();
  }

  void _close(VideoClip clip) {
    unawaited(
      _owner._engine
          .close(clip)
          .then<void>(
            (_) {},
            onError: (Object error, StackTrace stackTrace) {
              // A closed engine already freed every clip it issued: the host
              // shut down while this decode was ending. Any other failure is
              // a real one.
              if (error is VideoEngineClosed) return;
              FlutterError.reportError(
                FlutterErrorDetails(
                  exception: error,
                  stack: stackTrace,
                  library: 'video_decoder',
                  context: ErrorDescription('while closing a video clip'),
                ),
              );
            },
          ),
    );
  }
}

/// The key a playing paintable's leases go under: its own identity (no two
/// decodes share one), named after the content and its size, so a profiler
/// that lists the keys of a page upload can tell whose frames those are.
final class _LeaseKey {
  _LeaseKey(this.content, this.width, this.height);

  final Object content;
  final int width;
  final int height;

  @override
  String toString() => '$content@${width}x$height';
}
