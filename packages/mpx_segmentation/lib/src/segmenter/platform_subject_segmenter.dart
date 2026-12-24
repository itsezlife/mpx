import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_segmentation/src/diagnostics/segmentation_op.dart';
import 'package:mpx_segmentation/src/platform/segmentation_answer_decoder.dart';

/// The [SubjectSegmenter] over the system's own models: the one Google Play
/// services fetches on Android, the one built into iOS 17 and macOS 14.
///
/// Everywhere else, the web included, it is
/// [SegmentationAvailability.unavailable] from the start. Where it may work it
/// starts as [SegmentationAvailability.preparing] and does nothing until
/// [prepare]: on Android that can download the model.
///
/// A fetch that fell through leaves it preparing, without a progress: the
/// caller asks again when it likes. A run that cannot be done fails with
/// `memory`, `malformed` (the native side answered nonsense) or `failed`,
/// beside [SegmentationFailed.unavailable].
///
/// Whoever creates it calls [dispose].
final class PlatformSubjectSegmenter implements SubjectSegmenter {
  /// Creates a segmenter; nothing is asked of the platform yet.
  PlatformSubjectSegmenter()
    : _availability = ValueNotifier(
        _supported
            ? const SegmentationAvailability.preparing()
            : const SegmentationAvailability.unavailable(),
      );

  static const _methods = MethodChannel('dev.mpx.segmentation/methods');

  // One stream for every segmenter: a second `receiveBroadcastStream` on the
  // same channel would take the events away from the first.
  static final Stream<Object?> _$progress = const EventChannel(
    'dev.mpx.segmentation/progress',
  ).receiveBroadcastStream();

  // A browser on a phone reports the phone's platform, so the web is asked
  // about first.
  static bool get _supported =>
      !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.android ||
        TargetPlatform.iOS ||
        TargetPlatform.macOS => true,
        TargetPlatform.windows ||
        TargetPlatform.linux ||
        TargetPlatform.fuchsia => false,
      };

  final ValueNotifier<SegmentationAvailability> _availability;
  bool _$looking = false;
  bool _$disposed = false;

  @override
  ValueListenable<SegmentationAvailability> get availability => _availability;

  @override
  void prepare() {
    if (_$looking || _$disposed || !_supported) return;
    _$looking = true;
    unawaited(_look().whenComplete(() => _$looking = false));
  }

  Future<void> _look() async {
    final progress = _$progress.listen(
      (value) {
        if (value is! num) return;
        _settle(
          SegmentationAvailability.preparing(
            progress: value.toDouble().clamp(0, 1),
          ),
        );
      },
      // The progress is only shown; the answer below decides.
      onError: (Object _) {},
    );
    SegmentationAvailability found;
    String? code;
    try {
      found = switch (await _methods.invokeMethod<Object?>('prepare')) {
        'available' => const SegmentationAvailability.available(),
        'preparing' => const SegmentationAvailability.preparing(),
        _ => const SegmentationAvailability.unavailable(),
      };
    } on PlatformException catch (error) {
      found = const SegmentationAvailability.unavailable();
      code = error.code;
    } on MissingPluginException {
      found = const SegmentationAvailability.unavailable();
      code = 'noPlugin';
    }
    // Not awaited: the platform's answer to it changes nothing here.
    unawaited(progress.cancel());
    MpxDiagnostics.current.emit(
      MpxEventLevel.info,
      SegmentationOp.looked,
      fields: () => {
        'state': switch (found) {
          SegmentationAvailability$Available() => 'available',
          SegmentationAvailability$Preparing() => 'preparing',
          SegmentationAvailability$Unavailable() => 'unavailable',
        },
        'code': ?code,
      },
    );
    _settle(found);
  }

  void _settle(SegmentationAvailability value) {
    if (!_$disposed) _availability.value = value;
  }

  @override
  Future<SegmentedStill> segment(PixelImage still) async {
    if (_$disposed ||
        _availability.value is! SegmentationAvailability$Available) {
      throw _failed(SegmentationFailed.unavailable);
    }
    final clock = Stopwatch()..start();
    final SegmentedStill found;
    try {
      found = SegmentationAnswerDecoder(still.size).convert(
        await _methods.invokeMethod<Object?>('segment', {
          'width': still.size.width,
          'height': still.size.height,
          'rgba': still.rgba,
        }),
      );
    } on PlatformException catch (error, stackTrace) {
      // The model can go away between the look and the run: the system owns
      // it. Preparing again brings it back.
      if (error.code == SegmentationFailed.unavailable) {
        _settle(const SegmentationAvailability.preparing());
      }
      Error.throwWithStackTrace(_failed(error.code, error), stackTrace);
    } on MissingPluginException catch (error, stackTrace) {
      _settle(const SegmentationAvailability.unavailable());
      Error.throwWithStackTrace(
        _failed(SegmentationFailed.unavailable, error),
        stackTrace,
      );
    } on FormatException catch (error, stackTrace) {
      Error.throwWithStackTrace(_failed('malformed', error), stackTrace);
    }
    MpxDiagnostics.current.emit(
      MpxEventLevel.debug,
      SegmentationOp.segmented,
      fields: () => {
        'width': still.size.width,
        'height': still.size.height,
        'instances': found.instances.length,
        'milliseconds': clock.elapsedMilliseconds,
      },
    );
    return found;
  }

  // The code alone is reported: the cause is native text.
  static SegmentationFailed _failed(String code, [Object? cause]) {
    MpxDiagnostics.current.emit(
      code == SegmentationFailed.unavailable
          ? MpxEventLevel.debug
          : MpxEventLevel.error,
      SegmentationOp.failed,
      fields: () => {'code': code},
    );
    return SegmentationFailed(code, cause: cause);
  }

  /// Drops [availability]'s listeners; an answer still on its way is
  /// ignored. Safe to call twice.
  void dispose() {
    if (_$disposed) return;
    _$disposed = true;
    _availability.dispose();
  }
}
