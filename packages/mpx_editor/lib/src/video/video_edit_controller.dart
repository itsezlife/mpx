import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/video/video_cover_picker.dart';
import 'package:mpx_editor/src/video/video_edit_policy.dart';
import 'package:mpx_editor/src/video/video_edit_state.dart';
import 'package:mpx_editor/src/video/video_ladder.dart';
import 'package:mpx_editor/src/video/video_playback.dart';
import 'package:mpx_editor/src/video/video_seeker.dart';
import 'package:mpx_editor/src/video/video_strip.dart';
import 'package:mpx_editor/src/video/video_track.dart';

/// Trim, mute, quality and cover of one video, without a widget.
///
/// It takes and gives the recipe's [VideoPart] and the quality step of the
/// export settings, and drives the [VideoSurface] the video plays on: it
/// loops inside the trim, stands still under a held handle and shows the
/// frame there.
///
/// ```dart
/// final video = VideoEditController(
///   surface: surface,
///   source: source,
///   policy: VideoEditPolicy.$Android,
/// );
/// video
///   ..toggleMute()
///   ..moveHandle(VideoHandle.end, const Duration(seconds: 8));
/// final part = video.value.part;
/// ```
///
/// That much works on its own. A timeline adds a screen to it: it gives the
/// place of the strip ([layout]), draws the [strip] and the handles at [xOf],
/// and passes pointers on ([pointerDown] and the ones after it). The play
/// handle follows [playhead], which is read on every frame.
///
/// While a handle is held or a cover picked, other commands are dropped, not
/// queued. What happens once (a finished step) comes through
/// [addEventListener].
final class VideoEditController implements ValueListenable<VideoEditState> {
  /// Creates the tools of the video on [surface], which stays its maker's.
  ///
  /// [source] is what a transcoder reads from the file, [sourceBytes] its
  /// size: with a guess at first, the estimate and the steps are as good as
  /// the guess until [describe] brings the truth. Its duration must be known.
  ///
  /// [part] is the recipe's, [settings] the item's. A video longer than
  /// [limits] allow opens cut, and one that is always muted opens muted, so
  /// [value] may hold a part where none was given. Without a step in
  /// [settings] it starts at the ladder's default, by what [memory] holds of
  /// the last choice.
  VideoEditController({
    required this.surface,
    required SourceVideo source,
    required this.policy,
    this.limits = const VideoEditLimits(),
    this.memory,
    int? sourceBytes,
    VideoPart? part,
    ExportSettings settings = const ExportSettings(),
    @visibleForTesting VideoTimerStart startTimer = Timer.new,
  }) : _source = _checked(source),
       _sourceBytes = sourceBytes,
       _step = settings.videoStep,
       _startTimer = startTimer {
    _adopt(part);
    _seeker = VideoSeeker(surface, policy.seekInterval, startTimer);
    _wholeStrip = VideoStripReader(surface.frames, _publishStrip);
    _zoomedStrip = VideoStripReader(surface.frames, _publishStrip);
    _reported = _part;
    _state = ValueNotifier(_buildState());
    _applyLoop();
    if (_isMuted) _applySound();
    _readStill();
    unawaited(_recall());
  }

  static SourceVideo _checked(SourceVideo source) {
    if (source.duration > Duration.zero) return source;
    throw ArgumentError.value(source, 'source', 'has no duration');
  }

  /// The pointer may shake this far, in logical pixels, and still hold still.
  static const double _holdSlop = 2;

  /// The least video the strip zooms into.
  static const Duration _zoomFrom = Duration(seconds: 1);

  /// The longest side of a cover's or an avatar's still.
  static const int _stillSide = 1280;

  /// The video as it plays.
  final VideoSurface surface;

  /// How the tools answer.
  final VideoEditPolicy policy;

  /// What the scenario and the host allow.
  final VideoEditLimits limits;

  /// Where the last quality is remembered; null for nowhere.
  final EditorMemory? memory;

  final VideoTimerStart _startTimer;
  late final VideoSeeker _seeker;
  late final ValueNotifier<VideoEditState> _state;
  final ObserverList<ValueChanged<VideoEditEvent>> _listeners = ObserverList();
  bool _isDisposed = false;

  SourceVideo _source;
  int? _sourceBytes;
  // What the other tools make of the frames.
  GeometryPart? _geometry;
  bool _isDrawnOver = false;

  // --- The edit -------------------------------------------------------------

  late Duration _start;
  late Duration _end;
  late bool _isMuted;
  VideoCover? _cover;
  Duration? _avatarStart;
  VideoPart? _reported;

  // The user's step, now or at an earlier opening; null for the default.
  CompressionPreset? _step;
  CompressionPreset? _remembered;

  VideoEditPhase _phase = const VideoEditPhase$Idle();

  @override
  VideoEditState get value => _state.value;

  /// The settings of the item with the step the user sees. Hand these on, not
  /// the ones given: the estimate holds for this step only.
  ExportSettings settingsOver(ExportSettings settings) =>
      settings.withVideoStep(value.quality.step);

  /// The step the item came with or the user selected; null while the ladder's
  /// default holds.
  CompressionPreset? get chosenStep => _step;

  /// What a transcoder reads from the file, as far as it is known.
  SourceVideo get source => _source;

  /// Where the video plays, for the play handle.
  Duration get playhead => switch (_phase) {
    VideoEditPhase$Dragging() => _held,
    _ => surface.position,
  };

  /// Where the play handle was before a handle was taken, kept inside what is
  /// kept now; [playhead] while none is held.
  Duration get stoodAt => switch (_phase) {
    VideoEditPhase$Dragging() => _clamp(_stoodAt, _start, _end),
    _ => playhead,
  };
  Duration _stoodAt = Duration.zero;

  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _state.removeListener(listener);

  /// Calls [listener] for every [VideoEditEvent], after the [value] it comes
  /// with.
  void addEventListener(ValueChanged<VideoEditEvent> listener) =>
      _listeners.add(listener);

  /// Stops calling [listener].
  void removeEventListener(ValueChanged<VideoEditEvent> listener) =>
      _listeners.remove(listener);

  /// Releases the tools and their pictures; the [surface] stays.
  void dispose() {
    _isDisposed = true;
    _hold?.cancel();
    _seeker.stop();
    _picker?.close();
    _stillToken?.cancel();
    _wholeStrip.dispose();
    _zoomedStrip.dispose();
    _still.value?.dispose();
    _still.dispose();
    _strip.dispose();
    _heldAt.dispose();
    _state.dispose();
  }

  // --- What comes from outside ------------------------------------------------

  /// Takes a better description of the video: a transcoder has read the file.
  /// A held handle is let go.
  void describe(SourceVideo source, {int? sourceBytes}) {
    _checked(source);
    _release();
    final wasOffered = _offered.length;
    _source = source;
    _sourceBytes = sourceBytes ?? _sourceBytes;
    _adopt(_part);
    _reported = _part;
    _applyLoop();
    _publish();
    _layoutStrip();
    if (_offered.length != wasOffered) unawaited(_recall());
  }

  /// Takes what the other tools make of the frames, for the size of the
  /// result: the crop, and whether anything is drawn over them or changes
  /// their colours.
  void setPicture({GeometryPart? geometry, bool isDrawnOver = false}) {
    _geometry = geometry;
    _isDrawnOver = isDrawnOver;
    _publish();
  }

  /// Takes [part] as it is, from a history: at once, without a step, dropping
  /// what is going on. The quality is not part of a history.
  void restore(VideoPart? part) {
    _release(isSilent: true);
    _endPicking();
    _phase = const VideoEditPhase$Idle();
    _adopt(part);
    _reported = _part;
    _applyLoop();
    _applySound();
    _readStill();
    _publish();
  }

  // --- Commands ---------------------------------------------------------------

  bool get _isIdle => _phase is VideoEditPhase$Idle;
  // Nor while the steps are open: they lie beside the timeline.
  bool get _isIdleOrChoosing => switch (_phase) {
    VideoEditPhase$Idle() || VideoEditPhase$ChoosingQuality() => true,
    VideoEditPhase$Dragging() || VideoEditPhase$PickingCover() => false,
  };

  /// Turns the sound off, or on again.
  void toggleMute() {
    if (!_isIdle || !value.canMute) return;
    _isMuted = !_isMuted;
    _applySound();
    _publish();
    _report();
    if (_isMuted) _answer(VideoPlaybackEvent.muted);
  }

  /// Opens the quality steps, and returns whether it did. Where it did not,
  /// [VideoQuality.access] says why; while something is open it is dropped.
  bool openQuality() {
    if (!_isIdle || value.quality.access != VideoQualityAccess.open) {
      return false;
    }
    _phase = const VideoEditPhase$ChoosingQuality();
    _applySound();
    _answer(VideoPlaybackEvent.qualityChosen);
    _publish();
    return true;
  }

  /// Closes the quality steps.
  void closeQuality() {
    if (_phase is! VideoEditPhase$ChoosingQuality) return;
    _phase = const VideoEditPhase$Idle();
    _applySound();
    _publish();
    _answer(VideoPlaybackEvent.qualityClosed);
  }

  /// Tells whether the picture in the chosen quality is on its way
  /// ([VideoEditPhase$ChoosingQuality.isWaiting]); nothing while the steps are
  /// closed. What makes that picture tells it.
  void waitForQuality({required bool isWaiting}) {
    if (_isDisposed) return;
    if (_phase case VideoEditPhase$ChoosingQuality(
      isWaiting: final was,
    ) when was != isWaiting) {
      _phase = VideoEditPhase$ChoosingQuality(isWaiting: isWaiting);
      _publish();
    }
  }

  /// Sends the video at [step], one of the offered, and remembers it. It
  /// takes effect at once, so there is nothing to confirm.
  void selectStep(CompressionPreset step) {
    final quality = value.quality;
    if (!_isIdleOrChoosing ||
        quality.access != VideoQualityAccess.open ||
        !quality.steps.contains(step) ||
        step == quality.step) {
      return;
    }
    _step = step;
    if (_phase is VideoEditPhase$ChoosingQuality) {
      _answer(VideoPlaybackEvent.qualityChosen);
    }
    _publish();
    unawaited(_remember(step));
  }

  /// Opens the choice of a cover, or returns null: where there are no covers,
  /// and while something is open or held.
  VideoCoverPicker? openCover() {
    if (!_isIdle || !value.canCover) return null;
    _wasPlaying = surface.state.value.playing;
    _returnTo = surface.position;
    surface.pause();
    final picker = _picker = VideoCoverPicker(
      surface: surface,
      videoSize: _source.dimensions,
      range: VideoTrim(_start, _end),
      last: _lastFrame,
      time: _inside(switch (_cover) {
        VideoCover$Frame(:final time) => time,
        _ => surface.position,
      }),
      playSlop: policy.playSlop,
      seeker: VideoSeeker(surface, policy.seekInterval, _startTimer),
      onDone: _finishPicking,
    );
    _phase = const VideoEditPhase$PickingCover();
    _publish();
    return picker;
  }

  /// The choice of a cover while it is open, else null.
  VideoCoverPicker? get coverPicker => _picker;

  /// Closes the quality steps or the choice of a cover, for one level back;
  /// false when neither is open.
  bool closeOpen() {
    switch (_phase) {
      case VideoEditPhase$ChoosingQuality():
        closeQuality();
        return true;
      case VideoEditPhase$PickingCover():
        _picker!.cancel();
        return true;
      case VideoEditPhase$Idle() || VideoEditPhase$Dragging():
        return false;
    }
  }

  /// Takes the chosen cover away.
  void removeCover() {
    if (!_isIdle || _cover == null) return;
    _cover = null;
    _readStill();
    _publish();
    _report();
  }

  /// Moves [handle] to [time] as a finished drag would, for keys and for
  /// controls that are not dragged.
  void moveHandle(VideoHandle handle, Duration time) {
    if (!_isIdle || !_grab(handle)) return;
    _moveTo(time);
    _release();
  }

  /// The crop that makes a picture of [size] a cover: the largest cut about
  /// its centre with the shape of the video as it will be sent, or of one that
  /// is sent in the size [of].
  GeometryPart coverGeometryOf(MediaDimensions size, {MediaDimensions? of}) {
    final frame = of ?? value.output.compression.size;
    final scale = math.min(
      size.width / frame.width,
      size.height / frame.height,
    );
    final full = GeometryPart.full(size);
    return full
        .copyWith(size: SourceSize(frame.width * scale, frame.height * scale))
        .fittedTo(size);
  }

  /// What a size is called by; one a few lines beside it is called the same.
  static const List<int> _namedSides = [240, 360, 480, 540, 720, 1080, 1440];

  /// The steps that make a difference now, lowest first, for controls that
  /// name them: of the offered ones that make the same size, after a crop, only
  /// the first is there.
  List<VideoStepChoice> get stepChoices {
    final part = _part;
    final whole = _outputOf(null, part).compression.size;
    final choices = <VideoStepChoice>[];
    MediaDimensions? last;
    for (final step in _offered) {
      final size = _outputOf(step, part).compression.size;
      if (size == last) continue;
      last = size;
      final side = math.min(size.width, size.height);
      choices.add(
        VideoStepChoice(
          step: step,
          side: _namedSides.firstWhere(
            (named) => (side - named).abs() <= named * 0.02,
            orElse: () => side,
          ),
          isWhole: size == whole,
        ),
      );
    }
    return choices;
  }

  /// Which of [stepChoices] the video goes at.
  int get stepChoice {
    final step = value.quality.step.maxSide;
    return math.max(
      0,
      stepChoices.lastIndexWhere((choice) => choice.step.maxSide <= step),
    );
  }

  // --- Playing ----------------------------------------------------------------

  /// Whether the video plays, or goes on once what holds it lets go: not when
  /// the user paused it.
  bool get isPlaying => switch (_phase) {
    VideoEditPhase$Dragging(:final handle) => _playsAfter(_endOf(handle)),
    VideoEditPhase$PickingCover() => _playsAfter(
      VideoPlaybackEvent.coverClosed,
    ),
    VideoEditPhase$Idle() ||
    VideoEditPhase$ChoosingQuality() => surface.state.value.playing,
  };

  /// Plays the video, or pauses it. Dropped while a handle is held, a cover is
  /// picked or the picture in a chosen quality is on its way.
  void togglePlay() {
    if (!_isIdleOrChoosing) return;
    if (_phase case VideoEditPhase$ChoosingQuality(isWaiting: true)) return;
    isPlaying ? surface.pause() : surface.play();
  }

  VideoPlayback get _playback =>
      limits.hasAvatarStart ? policy.avatarPlayback : policy.playback;

  bool _isInTool = false;

  /// What goes on around the video: it plays or stands as the policy's
  /// [VideoEditPolicy.playback] says. The session and the surface of an editor
  /// tell it; a host with tools of its own over the video does.
  ///
  /// A tool closes the quality steps, except where they are always at hand.
  void happened(VideoPlaybackEvent event) {
    if (_isDisposed) return;
    switch (event) {
      case VideoPlaybackEvent.toolEntered:
        _isInTool = true;
        if (!policy.keepsQualityOpen) closeQuality();
        _applySound();
      case VideoPlaybackEvent.toolLeft:
        _isInTool = false;
        _applySound();
      case _:
        break;
    }
    _answer(event);
  }

  void _applySound() => surface.setMuted(
    muted:
        _isMuted ||
        _playback.isSilentInTools &&
            (_isInTool || _phase is VideoEditPhase$ChoosingQuality),
  );

  void _answer(VideoPlaybackEvent event) {
    final answer = _playback.answerTo(event);
    if (answer == VideoPlaybackAnswer.restart) surface.seekTo(_start);
    final plays = _playsAfter(event);
    if (plays == surface.state.value.playing) return;
    plays ? surface.play() : surface.pause();
  }

  bool _playsAfter(VideoPlaybackEvent event) =>
      switch (_playback.answerTo(event)) {
        VideoPlaybackAnswer.keep => surface.state.value.playing,
        VideoPlaybackAnswer.play || VideoPlaybackAnswer.restart => true,
        VideoPlaybackAnswer.resume => _wasPlaying,
        VideoPlaybackAnswer.pause => false,
      };

  static VideoPlaybackEvent _endOf(VideoHandle handle) => switch (handle) {
    VideoHandle.play => VideoPlaybackEvent.scrubbed,
    VideoHandle.start ||
    VideoHandle.end ||
    VideoHandle.range => VideoPlaybackEvent.trimmed,
  };

  // --- The timeline -----------------------------------------------------------

  VideoTrack? _track;
  VideoTrim? _zoom;
  late final VideoStripReader _wholeStrip;
  late final VideoStripReader _zoomedStrip;
  final ValueNotifier<VideoStrip?> _strip = ValueNotifier(null);

  /// The frames to draw under the timeline; null before [layout]. They stay
  /// while the timeline has no place, so one that comes back has them at once,
  /// and go with [dispose].
  ValueListenable<VideoStrip?> get strip => _strip;

  /// Gives the place of the strip, in the coordinates of the pointers, or
  /// takes it away with null. The handles stand beside it, so leave room for
  /// them. Call it outside of a build.
  void layout(Rect? place, {double pixelRatio = 1}) {
    if (_isDisposed) return;
    if (place == null || place.isEmpty) {
      _release();
      _track = null;
      _wholeStrip.rest();
      return;
    }
    _track = VideoTrack(
      rect: place,
      window: _whole,
      videoSize: _source.dimensions,
      pixelRatio: pixelRatio,
    );
    _layoutStrip();
  }

  /// Where [time] lies on the timeline; outside the place given to [layout]
  /// when the strip is zoomed in elsewhere. Null before [layout].
  double? xOf(Duration time) => _shownTrack?.xOf(time);

  VideoTrim get _whole => VideoTrim(Duration.zero, _source.duration);

  VideoTrack? get _shownTrack => switch (_zoom) {
    final zoom? => _track?.showing(zoom),
    null => _track,
  };

  void _layoutStrip() {
    if (_track case final track?) {
      _wholeStrip.show(_track = track.showing(_whole));
    }
  }

  void _publishStrip() =>
      _strip.value = _zoom == null ? _wholeStrip.strip : _zoomedStrip.strip;

  /// The handle at [x], or null. The play handle lies over the others inside
  /// the trim; from an end outwards, where that end's handle is drawn, the
  /// trim handle is taken, so a playhead resting on it never blocks it.
  VideoHandle? handleAt(double x) {
    final track = _shownTrack;
    if (track == null) return null;
    final (start, end) = (track.xOf(_start), track.xOf(_end));
    final isInside = x > start && x < end;
    final VideoEditPolicy(:playSlop, handleSlop: outside) = policy;
    if (playSlop > 0 &&
        (isInside || !value.canTrim) &&
        (x - track.xOf(playhead)).abs() <= playSlop) {
      return VideoHandle.play;
    }
    if (!value.canTrim) return null;
    final inside = math.min(
      policy.handleInside ?? outside,
      (end - start) * policy.handleShare,
    );
    if (x >= start - outside && x <= start + inside) return VideoHandle.start;
    return x >= end - inside && x <= end + outside ? VideoHandle.end : null;
  }

  int? _pointer;
  // From the handle to the pointer that holds it.
  double _grip = 0;
  double _x = 0;
  // The time shown while a handle is held.
  final ValueNotifier<Duration> _heldAt = ValueNotifier(Duration.zero);
  Duration get _held => _heldAt.value;
  set _held(Duration time) => _heldAt.value = time;

  /// Tells that a held handle moved [playhead]: [value] does not, since
  /// moving the play handle changes nothing about the video.
  Listenable get held => _heldAt;
  bool _wasPlaying = false;
  Duration _returnTo = Duration.zero;
  Timer? _hold;
  double _holdX = 0;

  /// A pointer came down at [x]. It takes the handle there; elsewhere inside
  /// the trim it brings the play handle to it, and beside it the trim itself
  /// where [VideoEditPolicy.movesRange]. Returns whether it was taken; a second
  /// pointer is not.
  bool pointerDown(int pointer, double x) {
    final track = _shownTrack;
    if (track == null || !_isIdle || !x.isFinite) return false;
    final handle = handleAt(x);
    final isBeside = x < track.xOf(_start) || x > track.xOf(_end);
    if (handle == null && isBeside && !policy.movesRange) return false;
    if (!_grab(handle ?? (isBeside ? VideoHandle.range : VideoHandle.play))) {
      return false;
    }
    _pointer = pointer;
    if (handle == null) {
      _grip = 0;
      _moveTo(track.timeAt(x));
    } else {
      _grip = x - track.xOf(_heldTime);
    }
    _x = x;
    _startHold(x);
    return true;
  }

  /// The pointer moved to [x].
  void pointerMove(int pointer, double x) {
    if (pointer != _pointer || !x.isFinite) return;
    _x = x;
    if ((x - _holdX).abs() > _holdSlop) _startHold(x);
    _moveTo(_shownTrack!.timeAt(x - _grip));
  }

  /// The pointer left, or was cancelled: what it moved stays.
  void pointerUp(int pointer) {
    if (pointer == _pointer) _release();
  }

  bool _grab(VideoHandle handle) {
    if (handle != VideoHandle.play && !value.canTrim) return false;
    _held = _stoodAt = playhead;
    _wasPlaying = surface.state.value.playing;
    surface.pause();
    _phase = VideoEditPhase$Dragging(handle);
    _publish();
    return true;
  }

  // Where the held handle is.
  Duration get _heldTime => switch (_phase) {
    VideoEditPhase$Dragging(handle: VideoHandle.start) => _start,
    VideoEditPhase$Dragging(handle: VideoHandle.end) => _end,
    VideoEditPhase$Dragging(handle: VideoHandle.range) =>
      _start + (_end - _start) ~/ 2,
    _ => playhead,
  };

  void _moveTo(Duration time) {
    final VideoEditPhase$Dragging(:handle) = _phase as VideoEditPhase$Dragging;
    final max = limits.maxDuration;
    final min = _leastOfDrag;
    final shown = _held;
    switch (handle) {
      case VideoHandle.start:
        _start = _clamp(time, Duration.zero, _end - min);
        // Past the longest, the other end comes along.
        if (max != null && _end - _start > max) _end = _start + max;
        _held = _start;
      case VideoHandle.end:
        _end = _clamp(time, _start + min, _source.duration);
        if (max != null && _end - _start > max) _start = _end - max;
        _held = _end;
      case VideoHandle.play:
        _held = _clamp(time, _start, _end);
        if (limits.hasAvatarStart) _avatarStart = _inside(_held);
        if (value.canCover && policy.coversByHead) {
          _cover = VideoCover.frame(_inside(_held));
        }
      case VideoHandle.range:
        final length = _end - _start;
        _start = _clamp(
          time - length ~/ 2,
          Duration.zero,
          _source.duration - length,
        );
        _end = _start + length;
        _held = _start;
    }
    if (handle != VideoHandle.play) _keepStillsInside();
    if (_held != shown) _seeker.seek(_held);
    _publish();
  }

  // Ends a drag: the last frame shows, the video goes on where it should, and
  // what changed is a step.
  void _release({bool isSilent = false}) {
    final phase = _phase;
    if (phase is! VideoEditPhase$Dragging) return;
    _hold?.cancel();
    _pointer = null;
    _seeker.flush();
    _phase = const VideoEditPhase$Idle();
    if (_zoom != null) {
      _zoom = null;
      _publishStrip();
      _zoomedStrip.clear();
    }
    _applyLoop();
    _answer(_endOf(phase.handle));
    _publish();
    if (!isSilent) _report();
  }

  // --- Zoom ---

  bool get _canZoom =>
      policy.zoomHold != null && _zoom == null && _source.duration > _zoomFrom;

  void _startHold(double x) {
    if (!_canZoom) return;
    _holdX = x;
    _hold?.cancel();
    _hold = _startTimer(policy.zoomHold!, _zoomIn);
  }

  // The strip shows what one of its frames stood for. The handle keeps its
  // place, so nothing jumps under the finger, and the zoomed time never
  // leaves the video.
  void _zoomIn() {
    final track = _track;
    if (_phase is! VideoEditPhase$Dragging || track == null) return;
    final length = _source.duration ~/ track.frameCount;
    if (length >= _source.duration || length < _frame * 2) return;
    final held = _heldTime;
    final start = held - _scaled(length, held, _source.duration);
    _zoom = VideoTrim(start, start + length);
    _grip = _x - _shownTrack!.xOf(held);
    _zoomedStrip.show(_shownTrack!, standIns: _wholeStrip.strip);
    _publish();
  }

  // --- Cover and avatar still -------------------------------------------------

  VideoCoverPicker? _picker;
  CancellationToken? _stillToken;
  Duration? _stillTime;
  final ValueNotifier<VideoFrame?> _still = ValueNotifier(null);

  /// The frame of the chosen cover, or the one an avatar opens on, for the
  /// controls that show it; null when none was chosen, while it is read, and
  /// for a cover that is a picture of the host's.
  ///
  /// It is the source's frame, 1280 pixels at most: the still that
  /// is sent is a photo render of the same time with the recipe. The
  /// controller owns it, so clone what is kept.
  ValueListenable<VideoFrame?> get still => _still;

  void _finishPicking(VideoCover? cover) {
    _endPicking();
    _phase = const VideoEditPhase$Idle();
    if (cover != null) _cover = cover;
    _keepStillsInside();
    _publish();
    _report();
  }

  // Lets the picker go, with the video where it was as it opened.
  void _endPicking() {
    if (_picker == null) return;
    _picker!.close();
    _picker = null;
    surface.seekTo(_returnTo);
    _answer(VideoPlaybackEvent.coverClosed);
  }

  void _keepStillsInside() {
    if (_cover case VideoCover$Frame(:final time)) {
      _cover = VideoCover.frame(_inside(time));
    }
    if (_avatarStart case final time?) _avatarStart = _inside(time);
  }

  // Reads the still when it is of another time than the last.
  void _readStill() {
    final time = switch (_cover) {
      VideoCover$Frame(:final time) => time,
      VideoCover$Image() => null,
      null => _avatarStart,
    };
    if (time == _stillTime) return;
    _stillTime = time;
    _stillToken?.cancel();
    if (time == null) {
      _setStill(null);
    } else {
      unawaited(_grabStill(time, _stillToken = CancellationToken()));
    }
  }

  Future<void> _grabStill(Duration time, CancellationToken token) async {
    try {
      final frame = await surface.frames.frameAt(
        time,
        maxSide: _stillSide,
        cancellation: token,
      );
      token.isCancelled ? frame?.dispose() : _setStill(frame);
    } on VideoFrameFailed catch (failure) {
      if (token.isCancelled) return;
      // Asked again with the next step.
      _stillTime = null;
      _setStill(null);
      _tell(VideoEditEvent$StillFailed(failure.code));
    }
  }

  void _setStill(VideoFrame? still) {
    final old = _still.value;
    _still.value = still;
    old?.dispose();
  }

  // --- Quality ----------------------------------------------------------------

  List<CompressionPreset> get _offered =>
      policy.ladder.offeredFor(_source.dimensions);

  VideoQuality get _quality {
    final offered = _offered;
    return VideoQuality(
      steps: offered,
      step: switch (_step) {
        final step? => VideoLadder.nearestOf(offered, step),
        null => policy.ladder.defaultOf(
          offered,
          remembered: _remembered,
          sourceBytes: _sourceBytes,
        ),
      },
      access: switch (offered.length) {
        _ when _isMuted => VideoQualityAccess.muted,
        1 => VideoQualityAccess.lowSource,
        _ => VideoQualityAccess.open,
      },
    );
  }

  static const String _remembering = 'quality';

  Future<void> _recall() async {
    final memory = this.memory;
    if (memory == null) return;
    final offered = _offered.length;
    CompressionPreset? found;
    await EditOp.memoryFailed.guard<void>(what: _remembering, () async {
      for (final key in policy.ladder.memoryKeys(offered)) {
        final name = await memory.read(key);
        found = CompressionPreset.values.asNameMap()[name];
        if (found != null) break;
      }
    });
    if (_isDisposed || offered != _offered.length) return;
    _remembered = found;
    _publish();
  }

  Future<void> _remember(CompressionPreset step) async {
    final memory = this.memory;
    if (memory == null) return;
    await EditOp.memoryFailed.guard<void>(
      what: _remembering,
      () => memory.write(
        policy.ladder.memoryKeys(_offered.length).first,
        step.name,
      ),
    );
  }

  // --- The part and the state -------------------------------------------------

  // How long one frame shows.
  Duration get _frame => Duration(
    microseconds:
        Duration.microsecondsPerSecond ~/
        (_source.frameRate ?? 25).clamp(1, 1000),
  );

  // The shortest range the handles leave.
  Duration get _shortest {
    final bound = limits.minDuration > Duration.zero
        ? limits.minDuration
        : policy.minTrim;
    final least = bound > _frame ? bound : _frame;
    return least < _source.duration ? least : _source.duration;
  }

  // The same while a pointer drags one of them.
  Duration get _leastOfDrag {
    final (track, least) = (_shownTrack, _shortest);
    if (track == null || _pointer == null) return least;
    final wide = track.window.duration * (policy.leastKept / track.rect.width);
    return wide > least && wide <= _end - _start ? wide : least;
  }

  bool get _canTrim {
    final max = limits.maxDuration;
    if (max != null && _source.duration > max) return true;
    return _source.duration >= policy.trimFrom && _shortest < _source.duration;
  }

  // The time of the last frame that is kept: at the end itself the next one
  // shows, which is cut.
  Duration get _lastFrame => _clamp(_end - _frame, _start, _end);

  Duration _inside(Duration time) => _clamp(time, _start, _lastFrame);

  static Duration _clamp(Duration time, Duration least, Duration most) =>
      time < least ? least : (time > most ? most : time);

  static Duration _scaled(Duration length, Duration part, Duration whole) =>
      length * (part.inMicroseconds / whole.inMicroseconds);

  // Takes over [part] as far as the video and the limits allow.
  void _adopt(VideoPart? part) {
    final duration = _source.duration;
    final own = (part ?? const VideoPart()).clampedTo(duration);
    _start = own.trim?.start ?? Duration.zero;
    _end = own.trim?.end ?? duration;
    if (limits.maxDuration case final max? when _end - _start > max) {
      _end = _start + max;
    }
    if (_end - _start < _shortest) {
      _start = _clamp(_start, Duration.zero, duration - _shortest);
      _end = _start + _shortest;
    }
    _isMuted = limits.alwaysMuted || own.muted;
    _cover = own.cover;
    _avatarStart = limits.hasAvatarStart ? own.avatarStart : null;
    _keepStillsInside();
  }

  VideoPart? get _part {
    final part = VideoPart(
      trim: VideoTrim(_start, _end),
      muted: _isMuted,
      cover: _cover,
      avatarStart: _avatarStart,
    ).clampedTo(_source.duration);
    return part.isIdentity ? null : part;
  }

  VideoTrim? _loopInside;

  /// Plays round [range] only, a part of what is kept, until it is given null:
  /// what is shown over the video has no more than that.
  void loopInside(VideoTrim? range) {
    if (_isDisposed || range == _loopInside) return;
    _loopInside = range;
    _applyLoop();
  }

  void _applyLoop() => surface.setLoop(
    _loopInside ??
        (_start > Duration.zero || _end < _source.duration
            ? VideoTrim(_start, _end)
            : null),
  );

  void _publish() => _state.value = _buildState();

  void _report() {
    _readStill();
    final part = value.part;
    if (part == _reported) return;
    _reported = part;
    _tell(VideoEditEvent$Step(part));
  }

  void _tell(VideoEditEvent event) {
    for (final listener in _listeners.toList(growable: false)) {
      if (_listeners.contains(listener)) listener(event);
    }
  }

  VideoOutput _outputOf(CompressionPreset? step, VideoPart? part) =>
      VideoOutput.of(
        _source,
        step: step,
        recipe: EditRecipe(
          source: RecipeSource(_source.dimensions, duration: _source.duration),
          geometry: _geometry,
          video: part,
        ),
        overlaid: _isDrawnOver,
        sourceBytes: _sourceBytes,
      );

  VideoEditState _buildState() {
    final part = _part;
    final quality = _quality;
    final output = _outputOf(quality.step, part);
    return VideoEditState(
      part: part,
      range: VideoTrim(_start, _end),
      window: _zoom ?? _whole,
      phase: _phase,
      canTrim: _canTrim,
      canMute: _source.hasAudio && !limits.alwaysMuted,
      isMuted: _isMuted,
      canCover:
          limits.hasCover &&
          // It goes as an animation, which has none.
          !_isMuted &&
          (_source.duration >= policy.coverFrom || _cover != null),
      quality: quality,
      output: output,
      refusal: _refusalOf(output),
    );
  }

  VideoEditRefusal? _refusalOf(VideoOutput output) {
    switch (_phase) {
      case VideoEditPhase$Dragging() || VideoEditPhase$PickingCover():
        return const VideoEditRefusal$Busy();
      case VideoEditPhase$Idle() || VideoEditPhase$ChoosingQuality():
    }
    final limit = limits.uploadLimit;
    final bytes = output.estimatedBytes;
    if (limit == null || bytes == null) return null;
    final margin = output.compression.passthrough ? 1.0 : policy.uploadMargin;
    if (bytes * margin <= limit) return null;
    return VideoEditRefusal$TooLarge(estimatedBytes: bytes, limit: limit);
  }
}
