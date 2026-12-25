import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/session/edit_result.dart';
import 'package:mpx_editor/src/session/edit_session.dart';
import 'package:mpx_editor/src/session/edit_session_state.dart';
import 'package:mpx_editor/src/video/video.dart';

/// A [VideoQualityPreview] over the edit of an open [EditSession]: once a
/// chosen quality stands for [quiet], the files of the edit as it is now are
/// made and the excerpt begins with them.
///
/// It is idle for a photo, while the session loads and once it is over, and
/// goes back to the original when the edit changes under it. Nothing it cannot
/// do is told: the original is there.
///
/// ```dart
/// final preview = SessionQualityPreview(
///   session: session,
///   previewOf: (video) => VideoQualityPreview(video: video, ...),
///   editsOf: (result) => PreparationEdits(...),
///   onSaved: made.add,
/// );
/// EditSurface(controller: surface, skin: skin, qualityPreview: preview);
/// // Before the video's player and the files of [onSaved] go:
/// await preview.close();
/// ```
final class SessionQualityPreview
    implements ValueListenable<QualityPreviewPhase> {
  /// Creates the preview of [session], which may still be loading.
  ///
  /// [previewOf] makes the preview of its video, null for none; [editsOf] says where the
  /// files of a result are; null where there are none to read. Each result
  /// goes to [onSaved] first: its files are the host's, as those of
  /// [EditSession.save] are.
  SessionQualityPreview({
    required EditSession session,
    required VideoQualityPreview? Function(VideoEditController video) previewOf,
    required PreparationEdits? Function(EditResult result) editsOf,
    required ValueChanged<EditResult> onSaved,
    this.quiet = const Duration(milliseconds: 120),
  }) : _session = session,
       _editsOf = editsOf,
       _onSaved = onSaved {
    unawaited(_open(previewOf));
  }

  /// How long a choice stands before it is shown.
  final Duration quiet;

  final EditSession _session;
  final PreparationEdits? Function(EditResult result) _editsOf;
  final ValueChanged<EditResult> _onSaved;
  final CancellationToken _cancellation = CancellationToken();
  final ValueNotifier<QualityPreviewPhase> _phase = ValueNotifier(
    const QualityPreviewPhase$Idle(),
  );

  VideoQualityPreview? _preview;
  VideoEditController? _video;
  Timer? _rest;
  Future<void>? _saving;
  Future<void>? _closed;
  bool _isStale = false;

  @override
  QualityPreviewPhase get value => _phase.value;

  @override
  void addListener(VoidCallback listener) => _phase.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _phase.removeListener(listener);

  /// Shows the original for good. Completes once the excerpt has let go of the
  /// video and of the files.
  Future<void> close() => _closed ??= _close();

  bool get _isClosed => _closed != null;

  Future<void> _open(
    VideoQualityPreview? Function(VideoEditController video) previewOf,
  ) async {
    final state = await _session.loaded;
    if (_isClosed || state is! EditSessionState$Editing) return;
    final video = _session.video;
    if (video == null) return;
    final preview = previewOf(video);
    if (preview == null) return;
    _video = video..addListener(_follow);
    _preview = preview..addListener(_show);
    _session.addListener(_follow);
    _session.recipe.addListener(_onEdit);
  }

  Future<void> _close() async {
    _rest?.cancel();
    _cancellation.cancel();
    _video?.removeListener(_follow);
    _session.removeListener(_follow);
    _session.recipe.removeListener(_onEdit);
    final preview = _preview?..dispose();
    _phase.value = const QualityPreviewPhase$Idle();
    await _saving;
    await preview?.released;
  }

  void _show() {
    if (_preview case final preview? when !_isClosed) {
      _phase.value = preview.value;
    }
  }

  // What is shown is of another edit.
  void _onEdit() {
    if (value is! QualityPreviewPhase$Chosen) _preview?.stop();
    _follow();
  }

  void _follow() {
    _rest?.cancel();
    if (_isClosed) return;
    if (_session.value is! EditSessionState$Editing) return _preview?.stop();
    if (_preview?.value is QualityPreviewPhase$Chosen) {
      _rest = Timer(quiet, _begin);
    }
  }

  void _begin() {
    // The end of what is going on tells again, and so does this.
    if (_saving != null) return;
    if (_session.value case EditSessionState$Editing(isBusy: false)) {
      _saving = _make().whenComplete(() {
        _saving = null;
        // It changed meanwhile.
        if (_isStale) _follow();
        _isStale = false;
      });
    }
  }

  Future<void> _make() async {
    final EditResult result;
    try {
      result = await _session.save(cancellation: _cancellation);
    } on Object catch (error, stackTrace) {
      if (_isClosed) return;
      EditOp.notFinished.report(error, stackTrace, what: 'video');
      return _preview?.stop();
    }
    _onSaved(result);
    if (_isClosed) return;
    if (_preview case final preview?
        when preview.value is QualityPreviewPhase$Chosen) {
      if (result.recipe != _session.recipe.value ||
          result.settings.videoStep != _video?.value.quality.step) {
        _isStale = true;
        return;
      }
      final edits = _editsOf(result);
      edits == null ? preview.stop() : preview.begin(edits);
    }
  }
}
