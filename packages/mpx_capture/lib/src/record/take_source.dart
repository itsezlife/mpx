import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_core/mpx_core.dart';

/// Where a [TakeSource] stands, as far as a session acts on it.
enum TakeStand {
  /// It does not record: not yet, no more, or it was asked to pause.
  still,

  /// It records.
  recording,

  /// It stopped by itself: the sound or the microphone was taken, or it is as
  /// long as its recorder lets it be. What it has is there for the asking.
  stopped,

  /// It broke down and has nothing.
  lost,
}

/// One recording as the session drives it, of a voice or of a round video.
abstract interface class TakeSource {
  /// Completes once it records, or fails with a [CaptureException].
  Future<void> get started;

  /// Tells of a change of what follows.
  Listenable get changes;

  /// Where it stands.
  TakeStand get stand;

  /// How much is recorded.
  Duration get elapsed;

  /// How loud it is, 0 to 1.
  double get level;

  /// The loudness so far, as in [RecordedTake.waveform]. Computed when asked.
  List<int> get waveform;

  /// The camera, once it gives frames; null without one.
  RecordPicture? get picture;

  /// What the camera can do and does; null without one.
  RecordCamera? get camera;

  /// Changes to the other camera while it records. Its [camera] tells how it
  /// goes; nothing is thrown.
  void switchCamera();

  /// Turns the light on or off while it records.
  void setFlash({required bool on});

  /// Brings the camera nearer by a pinch that is at [scale] now.
  void zoom(double scale);

  /// The pinch is over.
  void endZoom();

  /// Stands still until [resume].
  Future<void> pause();

  /// Goes on, or fails with a [CaptureException] and stands still.
  Future<void> resume();

  /// Finishes the take.
  Future<RecordedTake> stop();

  /// Drops the recording, also while it starts. A finished take stays.
  Future<void> cancel();

  /// Completes once the devices and the sound of a recording that ended are
  /// given back. Never fails.
  Future<void> get freed;
}
