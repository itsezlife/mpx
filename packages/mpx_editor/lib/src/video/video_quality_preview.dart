import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/video/video_edit_controller.dart';
import 'package:mpx_editor/src/video/video_edit_policy.dart';
import 'package:mpx_editor/src/video/video_edit_state.dart';
import 'package:mpx_editor/src/video/video_playback.dart';
import 'package:mpx_editor/src/video/video_seeker.dart';

/// The video in the quality the user chose, seen before it is sent: a short
/// range from where it stands, exported as the whole would be, whose picture
/// takes the place of the video's own.
///
/// The original stays the video: it keeps its sound, its playhead and its
/// controls. The excerpt is a silent picture that is brought to the original's
/// frame, or beside it as it plays, and only then shown; so neither the time
/// nor the picture jumps, and to stop is to show the original again.
///
/// Where the steps are opened and closed the video stands from the choice until
/// the excerpt shows ([VideoEditPhase$ChoosingQuality.isWaiting],
/// [VideoPlaybackEvent.qualityChosen]), the step it has is shown as they open,
/// and once the excerpt shows it stays: one that falls behind as it plays is
/// moved, not taken away.
///
/// ```dart
/// final preview = VideoQualityPreview(
///   video: video,
///   path: '/picked/clip.mp4',
///   excerpts: excerpts,
///   open: (path) => ...,
/// );
/// // Once the choice stands and its edit has its files:
/// if (preview.value is QualityPreviewPhase$Chosen) preview.begin(edits);
/// ```
///
/// ## Phases
///
/// | | another step | [begin] | made | aligned | failed | past the range | steps closed |
/// | --- | --- | --- | --- | --- | --- | --- | --- |
/// | idle | chosen | | | | | | |
/// | chosen | chosen | making | | | | | idle |
/// | making | chosen | | aiming | | idle | idle when made | idle |
/// | aiming | chosen | | | showing | idle | idle | idle |
/// | showing | chosen | | | | idle | idle | idle |
///
/// A step that sends the video as it is has nothing to show and leads to
/// idle. A failure is not told: the original is still there. A moved playhead,
/// a start and a pause are followed, over the original.
///
/// From [begin] on the original goes round the range, so the chosen quality is
/// seen for as long as the steps are open. Where the steps are always at hand
/// ([VideoEditPolicy.keepsQualityOpen]) the original plays on past a range that
/// is only a part of the video, and the excerpt goes there; a held handle and a
/// mute close the steps.
///
/// A playing original is met to about a frame. A player that starts too
/// unevenly for that is shown up to a tenth of a second beside it.
///
/// Such a video shows its frame first: a few frames are made before the range,
/// and drawn as [QualityPreviewPhase.still] until the excerpt is there. Told to
/// play meanwhile, it waits for the excerpt and then plays. The excerpts that
/// were made are kept until the steps are closed, so a step the user comes back
/// to is not made again ([VideoEditPolicy.previewsStill]). Moved past the range
/// as it stands, it begins anew from there.
///
/// [VideoEditPolicy.previewLength] is the length of the range; without one the
/// preview stays idle.
final class VideoQualityPreview
    implements ValueListenable<QualityPreviewPhase> {
  /// Creates the preview of the untouched video at [path], edited by [video].
  ///
  /// [open] opens a finished excerpt for it. Dispose of it before [video] and
  /// its surface.
  VideoQualityPreview({
    required VideoEditController video,
    required this.path,
    required VideoExcerpts excerpts,
    required QualityPreviewOpener open,
    @visibleForTesting VideoTimerStart startTimer = Timer.new,
  }) : _video = video,
       _excerpts = excerpts,
       _open = open,
       _startTimer = startTimer,
       _seen = video.chosenStep {
    _video.addListener(_onVideo);
    _video.surface.state.addListener(_onPlay);
  }

  /// How often the two pictures are compared.
  static const Duration _tickTime = Duration(milliseconds: 50);

  /// The same while a video that stands waits for its picture.
  static const Duration _soon = Duration(milliseconds: 25);

  /// The looks an original that was paused is given to come to stand.
  static const int _settling = 10;

  /// How many frames are made for one to be seen.
  static const int _stillFrames = 4;

  /// How long a playing excerpt settles before it is compared.
  static const Duration _settleTime = Duration(milliseconds: 150);

  /// How far ahead of a playing original the excerpt waits for it, at first
  /// and at most: a seek has to land meanwhile.
  static const Duration _leadFrom = Duration(milliseconds: 300);
  static const Duration _leadTo = Duration(milliseconds: 1200);

  /// The longest a player is believed to take to start: [_leadTo] less the
  /// time a seek needs.
  static const Duration _longestStart = Duration(milliseconds: 900);

  /// How long before its range ends a playing excerpt goes: before it runs
  /// out of frames.
  static const Duration _endMargin = Duration(milliseconds: 120);

  /// The ticks after which it is given up.
  static const int _patience = 120;

  /// The attempts to meet a playing original to the frame. After them [_near]
  /// will do: a player that takes a different time for each start may never be
  /// closer, and to show nothing would say that the choice changed nothing.
  static const int _attempts = 5;
  static const Duration _near = Duration(milliseconds: 100);

  /// How often a playing excerpt that shows is moved in one go. After them it
  /// stays as it runs.
  static const int _corrections = 3;

  /// How far beside a playing original it may get once it is shown: less than
  /// is heard against the original's sound.
  static const Duration _drift = Duration(milliseconds: 150);

  /// The looks after which an excerpt that stands on another frame than it was
  /// asked for will do.
  static const int _surely = 12;

  /// The original's file.
  final String path;

  final VideoEditController _video;
  final VideoExcerpts _excerpts;
  final QualityPreviewOpener _open;
  final VideoTimerStart _startTimer;

  final ValueNotifier<QualityPreviewPhase> _phase = ValueNotifier(
    const QualityPreviewPhase$Idle(),
  );
  final Set<Future<void>> _releases = {};
  CompressionPreset? _seen;
  bool _wasOpen = false;
  bool _isDisposed = false;

  VideoExcerpt? _excerpt;
  QualityPreviewPlayer? _player;

  // The frame that is shown first, with what it was asked for.
  VideoExcerpt? _stillExcerpt;
  QualityPreviewPlayer? _stillPlayer;
  Timer? _stillTicker;
  // Whether the user wants it to play before there is something to play.
  bool _isToPlay = false;

  // What was made since the steps were opened, of one recipe and range.
  final Map<CompressionPreset, VideoExcerpt> _kept = {};
  (EditRecipe, VideoTrim)? _keptOf;

  @override
  QualityPreviewPhase get value => _phase.value;

  @override
  void addListener(VoidCallback listener) => _phase.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _phase.removeListener(listener);

  /// Completes once every excerpt that ended has given its file, its player
  /// and the encoder back.
  Future<void> get released async {
    while (_releases.isNotEmpty) {
      await Future.wait(_releases.toList());
    }
  }

  /// Makes the excerpt of the chosen step: [edits] are what sending the video
  /// now would apply. Taken only while a choice waits for it, and only when
  /// [edits] have the step chosen last.
  void begin(PreparationEdits edits) {
    if (value is! QualityPreviewPhase$Chosen ||
        edits.settings.videoStep != _video.value.quality.step) {
      return;
    }
    if (_isComingToStand && _settled++ < _settling) {
      _settle?.cancel();
      _settle = _startTimer(_soon, () => begin(edits));
      return;
    }
    _edits = edits;
    final range = _rangeFor(edits);
    if (_keepsToRange) _video.loopInside(range);
    _setPhase(QualityPreviewPhase$Making(range));
    if (_kept[edits.settings.videoStep] case final kept?) {
      _excerpt = kept;
      unawaited(_watch(kept, range));
    } else if (_hasStill && range.duration > _stillLength * 2) {
      final at = _at;
      // From within the frame, which is its first then: a player opens on it
      // and need not seek.
      final part = _rangeAt(at + _frame * 3 ~/ 4, _stillLength);
      final still = _stillExcerpt = _excerpts.make(
        path,
        edits: edits,
        range: part,
      );
      unawaited(
        _showStill(still, part, at).whenComplete(() {
          // Only now: one encoder makes them, and the frame is waited for.
          if (_making case (
            final next,
            final range,
          ) when identical(next, edits)) {
            _making = null;
            _make(edits, range);
          }
        }),
      );
      _making = (edits, range);
    } else {
      _make(edits, range);
    }
  }

  // Whether the original was paused a moment ago, and does not know yet which
  // frame that left in the picture: a few beside where it was told to.
  bool get _isComingToStand {
    final surface = _video.surface;
    return _hasStill &&
        surface.effects != null &&
        surface.state.value is VideoSurfaceState$Ready &&
        !surface.state.value.playing &&
        surface.standingAt.value == null;
  }

  // The original is not where the excerpt is of. One that stands there is seen
  // from there: the steps are open for that.
  void _leave() {
    final VideoTrim(:start, :end) = _video.value.range;
    final at = _at;
    if (_edits case final edits?
        when _hasStill &&
            !_video.surface.state.value.playing &&
            at >= start - _frame &&
            at <= end) {
      _enter(const QualityPreviewPhase$Chosen());
      begin(edits);
    } else {
      stop();
    }
  }

  // What was begun last.
  PreparationEdits? _edits;
  Timer? _settle;
  int _settled = 0;

  bool get _hasStill => _keepsToRange && _video.policy.previewsStill;

  Duration get _stillLength => _frame * _stillFrames;

  void _make(PreparationEdits edits, VideoTrim range) {
    final excerpt = _excerpt = _excerpts.make(path, edits: edits, range: range);
    unawaited(_watch(excerpt, range, step: edits.settings.videoStep));
  }

  // The range what was made has, while the video stands in it.
  VideoTrim _rangeFor(PreparationEdits edits) {
    final at = _at;
    if (_keptOf case (
      final recipe,
      final range,
    ) when recipe == edits.recipe && at >= range.start && at < range.end) {
      return range;
    }
    _track(_giveAll(_takeKept()));
    final range = _rangeAt(at);
    _keptOf = (edits.recipe, range);
    return range;
  }

  List<VideoExcerpt> _takeKept() {
    final kept = _kept.values.toList();
    _kept.clear();
    _keptOf = null;
    return kept;
  }

  // After the players that may still read them.
  Future<void> _giveAll(List<VideoExcerpt> excerpts) async {
    if (excerpts.isEmpty) return;
    await Future.wait(_releases.toList());
    await Future.wait([for (final excerpt in excerpts) excerpt.release()]);
  }

  void _track(Future<void> release) {
    _releases.add(release);
    release.whenComplete(() => _releases.remove(release)).ignore();
  }

  // Opens [still], which is [part] of the video, for the frame of [target].
  Future<void> _showStill(
    VideoExcerpt still,
    VideoTrim part,
    Duration target,
  ) async {
    final String file;
    try {
      file = await still.file;
    } on PreparationException {
      // The excerpt itself may do better.
      return;
    }
    if (!identical(_stillExcerpt, still)) return;
    final player = _stillPlayer = _open(file);
    _setPhase(value);
    _lookStill(player.surface, part, target: target, landed: 0, looks: 0);
  }

  // Looks until the frame of [target] is there, and then whether the video
  // still stands on it. The excerpt may come first.
  void _lookStill(
    VideoSurface still,
    VideoTrim part, {
    required Duration target,
    required int landed,
    required int looks,
  }) {
    if (still.state.value is VideoSurfaceState$Failed ||
        !_isSameFrame(_at, target)) {
      _dropStill();
      return _setPhase(value);
    }
    final stands = still.standingAt.value != null;
    final isThere =
        _standsAt(target, part, still) || stands && looks > _looksOf(_surely);
    if (isThere && landed > 0 && !_isStillShown) {
      _isStillShown = true;
      _setPhase(value);
    }
    if (!_isStillShown && looks > _looksOf(_patience)) return;
    // One that opened on the frame needs no seek.
    if (still.state.value is VideoSurfaceState$Ready &&
        !_isStillAimed &&
        !isThere &&
        (stands || looks > _surely)) {
      _isStillAimed = true;
      still
        ..pause()
        ..seekTo(_inExcerpt(target, part));
    }
    _stillTicker = _startTimer(
      _soon,
      () => _lookStill(
        still,
        part,
        target: target,
        landed: isThere ? landed + 1 : 0,
        looks: looks + 1,
      ),
    );
  }

  bool _isStillAimed = false;
  bool _isStillShown = false;
  // What is made once the still is.
  (PreparationEdits, VideoTrim)? _making;

  // As many looks as [ticks] take: the looks at a standing video are closer.
  int _looksOf(int ticks) => _keepsToRange
      ? ticks * (_tickTime.inMilliseconds ~/ _soon.inMilliseconds)
      : ticks;

  // Nothing is there to be played yet: it plays once there is.
  void _onPlay() {
    if (!_isStillShown || !_video.surface.state.value.playing) return;
    switch (value) {
      case QualityPreviewPhase$Making() || QualityPreviewPhase$Aiming():
        _isToPlay = true;
        _video.surface.pause();
        _setPhase(value);
      case QualityPreviewPhase$Idle() ||
          QualityPreviewPhase$Chosen() ||
          QualityPreviewPhase$Showing():
    }
  }

  /// Shows the original again, and lets go of what was made. The next choice
  /// starts anew.
  void stop() {
    _enter(const QualityPreviewPhase$Idle());
    if (_keptOf != null) _track(_giveAll(_takeKept()));
  }

  /// Stops for good. Wait for [released] before the original's file goes.
  void dispose() {
    if (_isDisposed) return;
    _video.removeListener(_onVideo);
    _video.surface.state.removeListener(_onPlay);
    stop();
    _isDisposed = true;
    _phase.dispose();
  }

  // --- What the user does -----------------------------------------------------

  void _onVideo() {
    final step = _video.chosenStep;
    final VideoEditState(:phase, :quality) = _video.value;
    final isChoosing =
        phase is VideoEditPhase$ChoosingQuality ||
        _video.policy.keepsQualityOpen &&
            phase is VideoEditPhase$Idle &&
            quality.access == VideoQualityAccess.open;
    final isOpen = phase is VideoEditPhase$ChoosingQuality;
    final isNew = step != _seen || isOpen && !_wasOpen;
    _seen = step;
    _wasOpen = isOpen;
    if (!isChoosing || _video.policy.previewLength == null) return stop();
    if (!isNew) return;
    if (!_video.value.output.compression.passthrough) {
      return _enter(const QualityPreviewPhase$Chosen());
    }
    // The original is what is sent.
    _enter(const QualityPreviewPhase$Idle());
    if (isOpen) _video.happened(VideoPlaybackEvent.qualityShown);
  }

  // Nobody plays the original under a picture that is on its way: a player
  // that starts and one that has to meet it seldom agree.
  void _setPhase(QualityPreviewPhase next) {
    if (_isDisposed) return;
    // The still lies beneath until it has its frame.
    final still = switch (_stillPlayer) {
      final player? => (player.surface, isShown: _isStillShown),
      null => null,
    };
    final phase = switch (next) {
      QualityPreviewPhase$Making(:final range) => QualityPreviewPhase$Making(
        range,
        still: still,
      ),
      QualityPreviewPhase$Aiming(:final range, :final surface) =>
        QualityPreviewPhase$Aiming(range, surface, still: still),
      _ => next,
    };
    final wasShowing = value is QualityPreviewPhase$Showing;
    _phase.value = phase;
    if (!_keepsToRange) return;
    _video.waitForQuality(
      isWaiting: switch (phase) {
        QualityPreviewPhase$Idle() || QualityPreviewPhase$Showing() => false,
        QualityPreviewPhase$Making() ||
        QualityPreviewPhase$Aiming() when _isStillShown => _isToPlay,
        QualityPreviewPhase$Chosen() ||
        QualityPreviewPhase$Making() ||
        QualityPreviewPhase$Aiming() => true,
      },
    );
    if (!wasShowing && phase is QualityPreviewPhase$Showing) {
      _dropStill();
      _video.happened(VideoPlaybackEvent.qualityShown);
      if (_isToPlay) _video.surface.play();
      _isToPlay = false;
    }
  }

  void _dropStill() {
    final (player, excerpt) = (_stillPlayer, _stillExcerpt);
    _stillTicker?.cancel();
    _stillPlayer = null;
    _stillExcerpt = null;
    _isStillAimed = false;
    _isStillShown = false;
    if (excerpt != null) _track(_giveBack(player, excerpt));
  }

  // To a phase without an excerpt: what there was goes, but for what is kept.
  void _enter(QualityPreviewPhase phase) {
    if (_isDisposed) return;
    final (player, excerpt) = (_player, _excerpt);
    _player = null;
    _excerpt = null;
    _making = null;
    _settle?.cancel();
    _settled = 0;
    _ticker?.cancel();
    _next?.cancel();
    // The original shows before its stand-in goes.
    _isToPlay = false;
    _setPhase(phase);
    _dropStill();
    _video.loopInside(null);
    if (excerpt == null) return;
    player?.surface.pause();
    _track(_giveBack(player, _kept.containsValue(excerpt) ? null : excerpt));
  }

  Future<void> _giveBack(
    QualityPreviewPlayer? player,
    VideoExcerpt? excerpt,
  ) async {
    await player?.release();
    await excerpt?.release();
  }

  Future<void> _watch(
    VideoExcerpt excerpt,
    VideoTrim range, {
    CompressionPreset? step,
  }) async {
    final String file;
    try {
      file = await excerpt.file;
    } on PreparationException {
      if (identical(_excerpt, excerpt)) stop();
      return;
    }
    if (!identical(_excerpt, excerpt)) return;
    if (_hasStill && step != null) _kept[step] = excerpt;
    if (_at < range.start || _at > range.end) return _leave();
    final player = _player = _open(file);
    _setPhase(QualityPreviewPhase$Aiming(range, player.surface));
    _startup = Duration.zero;
    _starts = 0;
    _lead = _leadFrom;
    _tries = 0;
    _await();
    _tick();
  }

  // --- The range --------------------------------------------------------------

  // How long one frame shows, in microseconds.
  double get _frameUs =>
      Duration.microsecondsPerSecond /
      (_video.source.frameRate ?? 25).clamp(1, 1000);

  Duration get _frame => Duration(microseconds: _frameUs.round());

  /// Where the original plays, or the time of the frame it stands on.
  Duration get _at {
    final surface = _video.surface;
    if (surface.state.value.playing) return surface.position;
    // It knows; an even rate is a guess, worse the longer the video is.
    return surface.standingAt.value ?? _frameAt(surface.position);
  }

  // The time of the frame that shows at [time], which may be a rounding short
  // of it.
  Duration _frameAt(Duration time) => Duration(
    microseconds: ((time.inMicroseconds / _frameUs + 0.05).floor() * _frameUs)
        .round(),
  );

  // From half a frame before the one that shows: frames are sampled at their
  // middle then, where no rounding takes the one beside it.
  VideoTrim _rangeAt(Duration time, [Duration? part]) {
    final VideoTrim(:start, :end) = _video.value.range;
    final length = part ?? _video.policy.previewLength!;
    if (end - start <= length) return VideoTrim(start, end);
    var from = time - _frame ~/ 2;
    if (from + length > end) from = end - length;
    if (from < start) from = start;
    return VideoTrim(from, from + length);
  }

  // Where in the excerpt the frame of [time] is. An encoder keeps each frame's
  // own time or samples them at an even rate from the start; this is the
  // middle of what both agree on.
  Duration _inExcerpt(Duration time, VideoTrim range) {
    final own = (time - range.start).inMicroseconds;
    final sampled = math.max(0, (own / _frameUs - 0.05).ceil()) * _frameUs;
    final middle = Duration(
      microseconds: math.max(0, (sampled + own + _frameUs) / 2).round(),
    );
    final last = range.duration - _frame ~/ 4;
    return middle > last ? last : middle;
  }

  bool _isSameFrame(Duration one, Duration other) =>
      (one - other).abs() < _frame ~/ 2;

  // --- Bringing it to the original ----------------------------------------------

  Timer? _ticker;
  Timer? _next;
  int _waited = 0;
  int _tries = 0;

  // Where the excerpt waits, in the source's time; null to aim anew.
  Duration? _target;
  // Where the playing original was at the last look.
  Duration? _lastSeen;
  bool _isForPlaying = false;
  int _landed = 0;
  int _missed = 0;
  bool _isRunning = false;
  Duration _lead = _leadFrom;
  // How long the player takes from the command to the first frame that moves.
  Duration _startup = Duration.zero;
  int _starts = 0;
  Duration _last = Duration.zero;

  void _tick() {
    final isSoon = _keepsToRange && value is QualityPreviewPhase$Aiming;
    _ticker = _startTimer(isSoon ? _soon : _tickTime, _tick);
    switch (value) {
      case QualityPreviewPhase$Aiming(:final range, :final surface):
        _lookAiming(range, surface);
      case QualityPreviewPhase$Showing(:final range, :final surface):
        _lookShowing(range, surface);
      case QualityPreviewPhase$Idle() ||
          QualityPreviewPhase$Chosen() ||
          QualityPreviewPhase$Making():
    }
  }

  // Whether one of the two cannot play.
  bool _hasFailed(VideoSurface excerpt) =>
      _video.surface.state.value is VideoSurfaceState$Failed ||
      excerpt.state.value is VideoSurfaceState$Failed;

  // Whether the original left the range, or is about to.
  bool _isOutside(VideoTrim range) {
    final isPlaying = _video.surface.state.value.playing;
    final end = isPlaying ? range.end - _endMargin : range.end;
    return _at + _frame < range.start || _at > end;
  }

  // Whether the original plays round the range while the choice is seen. Not
  // where the steps are always at hand: nobody closes them there, and the rest
  // of the video would never come.
  bool get _keepsToRange => !_video.policy.keepsQualityOpen;

  // Whether the original comes back to the start of [range] at its end, where
  // the excerpt can be met in the next round.
  bool _comesRound(VideoTrim range) {
    final VideoTrim(:start, :end) = _video.value.range;
    return _video.surface.state.value.playing &&
        (_keepsToRange || range.start <= start && range.end >= end);
  }

  // Until the original goes on from another place: it is aimed anew then, and
  // what was tried before says nothing.
  void _waitForOriginal(VideoSurface excerpt) {
    _next?.cancel();
    _isRunning = false;
    _target = null;
    _tries = 0;
    excerpt.pause();
  }

  void _lookAiming(VideoTrim range, VideoSurface excerpt) {
    if (++_waited > _looksOf(_patience)) return stop();
    if (_hasFailed(excerpt)) return stop();
    if (_isOutside(range)) {
      return _comesRound(range) ? _waitForOriginal(excerpt) : _leave();
    }
    final (at, seen) = (_at, _lastSeen);
    final playing = _video.surface.state.value.playing;
    _lastSeen = playing ? at : null;
    // It turned round, or stands still though it plays: a player may set its
    // clock right after a turn.
    if (playing && seen != null && at <= seen) {
      return _waitForOriginal(excerpt);
    }
    switch (excerpt.state.value) {
      case VideoSurfaceState$Ready():
        break;
      case VideoSurfaceState$Loading() || VideoSurfaceState$Failed():
        return;
    }
    final target = _target;
    if (target == null || playing != _isForPlaying) {
      return _aim(range, excerpt);
    }
    if (_isRunning || (_next?.isActive ?? false)) return;
    if (!playing) {
      if (!_isSameFrame(_at, target)) return _aim(range, excerpt);
      if (!_standsAt(target, range, excerpt)) {
        _landed = 0;
        // Another frame of the chosen quality says more than none.
        if (excerpt.standingAt.value != null && ++_missed > _looksOf(_surely)) {
          _show(range, excerpt);
        }
        // Twice: the frame is in the picture a moment after it is told.
      } else if (++_landed > 1) {
        _show(range, excerpt);
      }
      return;
    }
    final left = target - _at - _startup;
    if (left < Duration.zero) {
      if (_lead < _leadTo) _lead *= 2;
      return _aim(range, excerpt);
    }
    if (_isNear(target, range, excerpt)) {
      _next = _startTimer(left, () => _run(range, excerpt));
    }
  }

  void _await() {
    _target = null;
    _lastSeen = null;
    _waited = 0;
    _missed = 0;
    _isRunning = false;
    _next?.cancel();
  }

  void _aim(VideoTrim range, VideoSurface excerpt) {
    _next?.cancel();
    _isRunning = false;
    _landed = 0;
    _isForPlaying = _video.surface.state.value.playing;
    final target = _target = _isForPlaying ? _at + _lead : _at;
    if (_isForPlaying) {
      if (target > range.end - _endMargin) {
        return _comesRound(range) ? _waitForOriginal(excerpt) : stop();
      }
      _tries++;
    }
    excerpt
      ..pause()
      ..seekTo(
        _isForPlaying ? target - range.start : _inExcerpt(target, range),
      );
  }

  // Whether the excerpt's picture is the frame of [target].
  bool _standsAt(Duration target, VideoTrim range, VideoSurface excerpt) {
    final stands = excerpt.standingAt.value;
    if (stands == null) return false;
    final aimed = _inExcerpt(target, range);
    // A frame that shows for long is told by its own time.
    final own = target - range.start;
    final least = (own < aimed ? own : aimed - _frame) - _frame ~/ 4;
    return stands >= least && stands <= aimed + _frame ~/ 4;
  }

  bool _isNear(Duration target, VideoTrim range, VideoSurface excerpt) {
    final stands = excerpt.standingAt.value;
    if (stands == null) return false;
    return (stands - (target - range.start)).abs() <
        _frame * 2 + const Duration(milliseconds: 100);
  }

  // The original reaches the frame the excerpt waits on.
  void _run(VideoTrim range, VideoSurface excerpt) {
    if (!_video.surface.state.value.playing) return _await();
    _isRunning = true;
    final from = excerpt.position;
    excerpt.play();
    // Counted from when it should move: before that nothing is to be seen.
    _compareIn(_startup + _settleTime, range, excerpt, from: from);
  }

  // Whether the excerpt, told to play at [from], runs with the original.
  void _compareIn(
    Duration time,
    VideoTrim range,
    VideoSurface excerpt, {
    required Duration from,
    Duration waited = Duration.zero,
  }) {
    _next = _startTimer(time, () {
      if (!_video.surface.state.value.playing ||
          _hasFailed(excerpt) ||
          _isOutside(range)) {
        return _await();
      }
      if (_lastSeen case final seen? when _at < seen) {
        return _waitForOriginal(excerpt);
      }
      // How long its start takes is not known before it moved.
      if (excerpt.position - from < _settleTime ~/ 2 &&
          waited < _longestStart) {
        return _compareIn(
          _settleTime,
          range,
          excerpt,
          from: from,
          waited: waited + _settleTime,
        );
      }
      final ahead = _aheadOf(range, excerpt);
      // Finer at first: how long a start takes is learnt from each.
      final most = switch (_tries) {
        < _attempts - 1 => _tolerance ~/ 2,
        <= _attempts => _tolerance,
        _ => _near,
      };
      if (ahead.abs() <= most) return _show(range, excerpt);
      // The mean of the starts so far: one takes longer than the next, and to
      // follow the last alone swings between them.
      _startup -= ahead ~/ ++_starts;
      if (_startup < Duration.zero) _startup = Duration.zero;
      if (_startup > _longestStart) _startup = _longestStart;
      _aim(range, excerpt);
    });
  }

  // How far the playing excerpt is before the original.
  Duration _aheadOf(VideoTrim range, VideoSurface excerpt) {
    final ahead = range.start + excerpt.position - _video.surface.position;
    // One of them may be round already.
    if (!_comesRound(range) || ahead.abs() < range.duration ~/ 2) return ahead;
    return ahead.isNegative ? ahead + range.duration : ahead - range.duration;
  }

  // About a frame, which the eye takes for the same picture.
  Duration get _tolerance =>
      Duration(microseconds: _frameUs.clamp(20000, 40000).round());

  // --- Shown --------------------------------------------------------------------

  void _show(VideoTrim range, VideoSurface excerpt) {
    _last = _at;
    _landed = 0;
    _tries = 0;
    _setPhase(QualityPreviewPhase$Showing(range, excerpt));
  }

  void _lookShowing(VideoTrim range, VideoSurface excerpt) {
    if (_hasFailed(excerpt)) return stop();
    if (_isOutside(range) && !_comesRound(range)) return _leave();
    final playing = _video.surface.state.value.playing;
    final at = _at;
    final (last, wasPlaying) = (_last, _isForPlaying);
    _last = at;
    _isForPlaying = playing;
    if (playing != wasPlaying) {
      _landed = 0;
      _tries = 0;
      if (playing) return excerpt.play();
      _target = at;
      excerpt
        ..pause()
        ..seekTo(_inExcerpt(at, range));
      return;
    }
    if (!playing) {
      if (!_isSameFrame(at, _target ?? last)) _aimAgain(range, excerpt);
      return;
    }
    if (at + _frame < last) {
      // Round the loop's end, where the excerpt goes round as well; they are
      // compared once both are. Before the end it only set its clock right.
      _landed = 0;
      _tries = 0;
      return last > range.end - _leadTo ? null : _aimAgain(range, excerpt);
    }
    // Both start at their own pace; a moment decides nothing.
    if (++_landed * _tickTime.inMilliseconds < _settleTime.inMilliseconds) {
      return;
    }
    final ahead = _aheadOf(range, excerpt);
    if (ahead.abs() <= _drift) return;
    _keepsToRange ? _catchUp(range, excerpt, ahead) : _aimAgain(range, excerpt);
  }

  // Moves an excerpt that shows and plays to where the original will be once
  // it goes on from there: a small jump, where the original in its place would
  // say that the choice changed nothing.
  void _catchUp(VideoTrim range, VideoSurface excerpt, Duration ahead) {
    if (_tries >= _corrections) return;
    _startup -= ahead;
    if (_startup < Duration.zero) _startup = Duration.zero;
    if (_startup > _longestStart) _startup = _longestStart;
    final target = _at + _startup;
    // The next round starts anew.
    if (target > range.end - _endMargin) return;
    _tries++;
    _landed = -_settleTime.inMilliseconds ~/ _tickTime.inMilliseconds;
    excerpt.seekTo(target - range.start);
  }

  void _aimAgain(VideoTrim range, VideoSurface excerpt) {
    _setPhase(QualityPreviewPhase$Aiming(range, excerpt));
    _await();
    _aim(range, excerpt);
  }
}

/// Opens the file of an excerpt to be shown over the original.
typedef QualityPreviewOpener = QualityPreviewPlayer Function(String path);

/// An excerpt that is open.
final class QualityPreviewPlayer {
  /// Creates it around [surface]; [release] gives it back.
  const QualityPreviewPlayer({required this.surface, required this.release});

  /// The excerpt as it plays: without a sound, and able to tell the frame it
  /// stands still on.
  final VideoSurface surface;

  /// Gives the [surface] back; the file goes once it completes. It may wait
  /// until nothing draws the surface any more.
  final Future<void> Function() release;
}

/// Where a [VideoQualityPreview] stands.
@immutable
sealed class QualityPreviewPhase {
  const QualityPreviewPhase();

  /// The excerpt that is open, and whether it is drawn in place of the
  /// original or beneath it, to be there at once; null while there is none.
  (VideoSurface surface, {bool isShown})? get excerpt => switch (this) {
    QualityPreviewPhase$Aiming(:final surface) => (surface, isShown: false),
    QualityPreviewPhase$Showing(:final surface) => (surface, isShown: true),
    QualityPreviewPhase$Idle() ||
    QualityPreviewPhase$Chosen() ||
    QualityPreviewPhase$Making() => null,
  };

  /// The frame the video stands on in the chosen quality, until the [excerpt]
  /// is there: drawn in place of the original with the [excerpt] beneath, or
  /// beneath the original itself, to have its picture. Null while there is
  /// none.
  (VideoSurface surface, {bool isShown})? get still => switch (this) {
    QualityPreviewPhase$Making(:final still) ||
    QualityPreviewPhase$Aiming(:final still) => still,
    QualityPreviewPhase$Idle() ||
    QualityPreviewPhase$Chosen() ||
    QualityPreviewPhase$Showing() => null,
  };
}

/// The original shows, and nothing is under way.
final class QualityPreviewPhase$Idle extends QualityPreviewPhase {
  /// Creates the phase.
  const QualityPreviewPhase$Idle();

  @override
  bool operator ==(Object other) => other is QualityPreviewPhase$Idle;

  @override
  int get hashCode => (QualityPreviewPhase$Idle).hashCode;
}

/// A step was chosen, and waits for `VideoQualityPreview.begin`.
final class QualityPreviewPhase$Chosen extends QualityPreviewPhase {
  /// Creates the phase.
  const QualityPreviewPhase$Chosen();

  @override
  bool operator ==(Object other) => other is QualityPreviewPhase$Chosen;

  @override
  int get hashCode => (QualityPreviewPhase$Chosen).hashCode;
}

/// The excerpt is being made.
final class QualityPreviewPhase$Making extends QualityPreviewPhase {
  /// Creates the phase.
  const QualityPreviewPhase$Making(this.range, {this.still});

  /// The range of the source it is of.
  final VideoTrim range;

  @override
  final (VideoSurface surface, {bool isShown})? still;

  @override
  bool operator ==(Object other) =>
      other is QualityPreviewPhase$Making &&
      other.range == range &&
      other.still == still;

  @override
  int get hashCode => Object.hash(QualityPreviewPhase$Making, range, still);
}

/// The excerpt is open and brought to the original, which still shows. Draw
/// [surface] beneath it, so that its picture is there when it is wanted.
final class QualityPreviewPhase$Aiming extends QualityPreviewPhase {
  /// Creates the phase.
  const QualityPreviewPhase$Aiming(this.range, this.surface, {this.still});

  @override
  final (VideoSurface surface, {bool isShown})? still;

  /// The range of the source it is of.
  final VideoTrim range;

  /// The excerpt.
  final VideoSurface surface;

  @override
  bool operator ==(Object other) =>
      other is QualityPreviewPhase$Aiming &&
      other.range == range &&
      other.surface == surface &&
      other.still == still;

  @override
  int get hashCode =>
      Object.hash(QualityPreviewPhase$Aiming, range, surface, still);
}

/// The excerpt has the original's picture: draw [surface] instead of it.
final class QualityPreviewPhase$Showing extends QualityPreviewPhase {
  /// Creates the phase.
  const QualityPreviewPhase$Showing(this.range, this.surface);

  /// The range of the source it is of.
  final VideoTrim range;

  /// The excerpt.
  final VideoSurface surface;

  @override
  bool operator ==(Object other) =>
      other is QualityPreviewPhase$Showing &&
      other.range == range &&
      other.surface == surface;

  @override
  int get hashCode => Object.hash(QualityPreviewPhase$Showing, range, surface);
}
