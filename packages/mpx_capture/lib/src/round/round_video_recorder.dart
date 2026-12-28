import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_core/mpx_core.dart';

/// Which camera a round video records from.
enum CameraFacing {
  /// The camera on the screen's side.
  front,

  /// The camera on the far side.
  back,
}

/// How a round video goes from one camera to the other, in its preview and in
/// its file alike.
///
/// Where the device keeps both cameras open ([keepsBothOpen]) there is nothing
/// to bridge: the other camera's next frame follows. Otherwise the last picture
/// blurs until the other camera gives frames, then the new picture comes over
/// it and clears up; the file gets frames all the while.
@immutable
final class RoundCameraChange {
  /// Creates a look; the defaults are the preset of Android.
  const RoundCameraChange({
    this.keepsBothOpen = true,
    this.blur = 4 / 48 * 1.15,
    this.shortestReveal = const Duration(milliseconds: 210),
    this.longestReveal = const Duration(milliseconds: 300),
    this.mixShare = .45,
  }) : assert(blur >= 0, 'blur must not be negative'),
       assert(mixShare > 0 && mixShare <= 1, 'mixShare is a share');

  /// The old picture stands and the new one fades in over it: the preset of
  /// iOS.
  static const RoundCameraChange crossFade = RoundCameraChange(
    blur: 0,
    shortestReveal: Duration(milliseconds: 200),
    longestReveal: Duration(milliseconds: 200),
    mixShare: 1,
  );

  /// Whether a recording keeps both cameras open where the device can. Only
  /// Android has it.
  final bool keepsBothOpen;

  /// The blur the last picture grows to, as a share of the side; 0 for none.
  /// Apple's platforms do not blur.
  final double blur;

  /// How long the new picture takes to come after the longest waits.
  final Duration shortestReveal;

  /// How long it takes after a short one.
  final Duration longestReveal;

  /// The part of that time the two pictures are mixed; the new one clears up
  /// in the rest.
  final double mixShare;

  @override
  bool operator ==(Object other) =>
      other is RoundCameraChange &&
      other.keepsBothOpen == keepsBothOpen &&
      other.blur == blur &&
      other.shortestReveal == shortestReveal &&
      other.longestReveal == longestReveal &&
      other.mixShare == mixShare;

  @override
  int get hashCode =>
      Object.hash(keepsBothOpen, blur, shortestReveal, longestReveal, mixShare);

  @override
  String toString() =>
      'RoundCameraChange(both open: $keepsBothOpen, blur: $blur, '
      'reveal: $shortestReveal - $longestReveal, mix: $mixShare)';
}

/// The encoding and limits of a round video message.
///
/// The defaults are the shared values: a 384 px square, about 1 Mbps H.264 at
/// 30 fps with a keyframe every second, 64 kbps AAC, at most 60 seconds. A
/// host that gets other values from its server passes them here.
@immutable
final class RoundVideoConfig {
  /// Creates a config; [side] must be even and at least 2.
  const RoundVideoConfig({
    this.side = 384,
    this.videoBitrate = 1000000,
    this.frameRate = 30,
    this.audioBitrate = 64000,
    this.maxDuration = const Duration(seconds: 60),
    this.camera = CameraFacing.front,
    this.mirrorsFront = true,
    this.change = const RoundCameraChange(),
    this.holdsPicture = const Duration(seconds: 5),
    this.longestBlack = const Duration(milliseconds: 600),
  }) : assert(side >= 2 && side % 2 == 0, 'side must be even and >= 2');

  /// Width and height of the square output, in pixels.
  final int side;

  /// The video bitrate in bits per second.
  final int videoBitrate;

  /// Frames per second.
  final int frameRate;

  /// The mono AAC bitrate in bits per second.
  final int audioBitrate;

  /// The longest recording; reaching it finishes the recording.
  final Duration maxDuration;

  /// The camera to start with.
  final CameraFacing camera;

  /// Whether the front camera's picture is left to right as in a mirror, in
  /// the preview and in the file. The back camera's never is.
  final bool mirrorsFront;

  /// How the picture goes from one camera to the other.
  final RoundCameraChange change;

  /// How long the texture keeps its last frame once the recording ended, for
  /// a skin that still moves it to its message.
  final Duration holdsPicture;

  /// How long a camera that opens with black frames is waited for: until its
  /// first picture they are neither shown nor recorded. What is still black
  /// after that is taken as the picture; zero takes every frame. Only Android
  /// has it.
  final Duration longestBlack;

  /// The same with [camera] to start with; itself where that is null.
  RoundVideoConfig withCamera(CameraFacing? camera) =>
      camera == null || camera == this.camera
      ? this
      : RoundVideoConfig(
          side: side,
          videoBitrate: videoBitrate,
          frameRate: frameRate,
          audioBitrate: audioBitrate,
          maxDuration: maxDuration,
          camera: camera,
          mirrorsFront: mirrorsFront,
          change: change,
          holdsPicture: holdsPicture,
          longestBlack: longestBlack,
        );

  @override
  bool operator ==(Object other) =>
      other is RoundVideoConfig &&
      other.side == side &&
      other.videoBitrate == videoBitrate &&
      other.frameRate == frameRate &&
      other.audioBitrate == audioBitrate &&
      other.maxDuration == maxDuration &&
      other.camera == camera &&
      other.mirrorsFront == mirrorsFront &&
      other.change == change &&
      other.holdsPicture == holdsPicture &&
      other.longestBlack == longestBlack;

  @override
  int get hashCode => Object.hash(
    side,
    videoBitrate,
    frameRate,
    audioBitrate,
    maxDuration,
    camera,
    mirrorsFront,
    change,
    holdsPicture,
    longestBlack,
  );

  @override
  String toString() =>
      'RoundVideoConfig(${side}px, $videoBitrate bps @ $frameRate fps, '
      'audio $audioBitrate bps, max $maxDuration, $camera)';
}

/// Records round video messages: a square crop of the camera with
/// microphone audio, written as an MP4 while a preview shows.
///
/// Camera and microphone permissions are this package's; [requestPermission]
/// asks for both. Implementations: `PlatformRoundVideoRecorder` (CameraX
/// through a GL stage into MediaCodec on Android, AVCaptureSession into
/// AVAssetWriter on iOS and macOS) and the fake in `testing.dart`; both meet
/// `RoundVideoRecorderContract`.
abstract interface class RoundVideoRecorder {
  /// Whether [requestPermission] would put a question to the person now,
  /// instead of answering at once. Asks nothing and never fails: null where the
  /// platform does not tell.
  Future<bool?> wouldAsk();

  /// The cameras a recording can start with and change to; empty without one.
  /// Asks nothing, opens nothing and never fails: null where the platform does
  /// not tell. The first look may take some tenths of a second.
  Future<Set<CameraFacing>?> listCameras();

  /// Asks for camera and microphone access; true when both are granted.
  Future<bool> requestPermission();

  /// Opens the camera and starts recording into [outputPath] (an MP4; an
  /// existing file is replaced).
  ///
  /// Completes once frames flow. Throws [CapturePermissionDenied] without
  /// access, [CaptureFailed] when no camera can be opened.
  Future<RoundVideoRecording> start({
    required String outputPath,
    RoundVideoConfig config = const RoundVideoConfig(),
  });
}

/// One round video being recorded.
///
/// [job] reports progress (recorded time over the longest allowed) and
/// settles with the file when [stop] is called or the longest allowed time is
/// reached; [CaptureJob.cancel] discards it. Every control is a no-op once the
/// job settled.
abstract interface class RoundVideoRecording {
  /// Progress, output and cancel.
  CaptureJob get job;

  /// The config the recording runs with.
  RoundVideoConfig get config;

  /// The texture that shows the camera, or null when there is none (a fake).
  /// It keeps its last frame for [RoundVideoConfig.holdsPicture] after the end.
  int? get textureId;

  /// The size of the preview frames; the preview is cropped to a square
  /// from their centre, as the output is.
  MediaDimensions get previewSize;

  /// The camera recording now.
  CameraFacing get camera;

  /// Whether the [camera] has a light of its own. Changes with the camera.
  bool get hasTorch;

  /// Turns the light of the [camera] on or off and tells whether it is on now.
  /// It goes out by itself with a pause, a change of the camera and the end.
  Future<bool> setTorch({required bool on});

  /// How near the [camera] comes; 1 when it does not. Changes with the camera.
  double get largestZoom;

  /// Brings the [camera] to [ratio] times its own width, held inside what it
  /// can, in the time of [over]. It is at 1 again after a pause and a change of
  /// the camera.
  Future<void> setZoom(double ratio, {Duration over = Duration.zero});

  /// Whether recording is paused (the preview keeps running).
  bool get isPaused;

  /// Stops adding frames until [resume]; paused time is not recorded.
  Future<void> pause();

  /// Continues after [pause].
  Future<void> resume();

  /// Moves to the other camera without breaking the recording; returns the
  /// camera now in use (the same one when the device has no other), once its
  /// first frame is shown.
  Future<CameraFacing> switchCamera();

  /// Finishes the file; the same future as [job]'s output.
  Future<CaptureOutput> stop();
}
