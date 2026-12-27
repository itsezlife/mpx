import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/record/record_at_longest.dart';
import 'package:mpx_capture/src/round/round_video_recorder.dart';
import 'package:mpx_capture/src/round/round_zoom_rules.dart';
import 'package:mpx_core/mpx_core.dart';

/// How long a round video of a record session may be and how it is encoded,
/// as one replaceable value.
@immutable
final class RoundRecordPolicy {
  /// Creates a policy.
  const RoundRecordPolicy({
    required this.shortest,
    required this.longest,
    this.atLongest = RecordAtLongest.preview,
    this.config = const RoundVideoConfig(),
    this.trim,
    this.switchesCamera = true,
    this.remembersCamera = false,
    this.lightsScreen = true,
    this.lightsTorch = true,
    this.keepsFlash = false,
    this.zoom,
    this.offersGrowingOutput = false,
  });

  /// The preset of [platform].
  factory RoundRecordPolicy.of(SoundPlatform platform) => switch (platform) {
    SoundPlatform.android => android,
    SoundPlatform.ios => ios,
    SoundPlatform.desktop => desktop,
    SoundPlatform.web => web,
  };

  /// Android.
  static const RoundRecordPolicy android = RoundRecordPolicy(
    shortest: Duration(milliseconds: 800),
    longest: Duration(milliseconds: 59500),
    config: RoundVideoConfig(side: 480, videoBitrate: 1200000),
    trim: RecordTrimRules.android,
    remembersCamera: true,
    zoom: RoundZoomRules.android,
  );

  /// iOS.
  static const RoundRecordPolicy ios = RoundRecordPolicy(
    shortest: Duration(seconds: 1),
    longest: Duration(milliseconds: 59500),
    config: RoundVideoConfig(side: 400, change: RoundCameraChange.crossFade),
    trim: RecordTrimRules.ios,
    keepsFlash: true,
    zoom: RoundZoomRules.ios,
  );

  /// The desktop.
  static const RoundRecordPolicy desktop = RoundRecordPolicy(
    shortest: Duration(milliseconds: 200),
    longest: Duration(minutes: 1),
    config: RoundVideoConfig(side: 400, videoBitrate: 2000000),
    switchesCamera: false,
    lightsScreen: false,
    lightsTorch: false,
  );

  /// The web.
  static const RoundRecordPolicy web = RoundRecordPolicy(
    shortest: Duration(milliseconds: 500),
    longest: Duration(minutes: 1),
    config: RoundVideoConfig(side: 400, videoBitrate: 1200000),
    switchesCamera: false,
    lightsScreen: false,
    lightsTorch: false,
  );

  /// A round shorter than this is dropped where it ends.
  final Duration shortest;

  /// How long a round may be. The recorder ends it by itself at the
  /// [config]'s `maxDuration`, whatever this says.
  final Duration longest;

  /// What happens at [longest].
  final RecordAtLongest atLongest;

  /// The encoding, and the camera to start with.
  final RoundVideoConfig config;

  /// How a round may be cut in its preview; null when it may not. Without a
  /// `Transcoder` none is.
  final RecordTrimRules? trim;

  /// Whether the camera can be changed while a round records.
  final bool switchesCamera;

  /// Whether a round starts with the camera the last one was recorded with,
  /// whatever chat that was in, and only the first ever with the [config]'s.
  /// Otherwise each starts with the [config]'s.
  final bool remembersCamera;

  /// Whether the screen is the light of the front camera.
  final bool lightsScreen;

  /// Whether the back camera's own light is offered, where it has one.
  final bool lightsTorch;

  /// Whether a light that is on stays wanted when the camera changes, and is
  /// the other camera's then. Otherwise it goes out.
  final bool keepsFlash;

  /// How a pinch brings the camera nearer; null when it does not.
  final RoundZoomRules? zoom;

  /// Whether the file is to be offered to the sender while it grows. Off in
  /// every preset, and without effect: no recorder writes a round that can be
  /// read before it is whole.
  final bool offersGrowingOutput;

  /// A copy with the given values replaced. [trim] and [zoom] are functions,
  /// since null is a value of them.
  RoundRecordPolicy copyWith({
    Duration? shortest,
    Duration? longest,
    RecordAtLongest? atLongest,
    RoundVideoConfig? config,
    ValueGetter<RecordTrimRules?>? trim,
    bool? switchesCamera,
    bool? remembersCamera,
    bool? lightsScreen,
    bool? lightsTorch,
    bool? keepsFlash,
    ValueGetter<RoundZoomRules?>? zoom,
    bool? offersGrowingOutput,
  }) => RoundRecordPolicy(
    shortest: shortest ?? this.shortest,
    longest: longest ?? this.longest,
    atLongest: atLongest ?? this.atLongest,
    config: config ?? this.config,
    trim: trim == null ? this.trim : trim(),
    switchesCamera: switchesCamera ?? this.switchesCamera,
    remembersCamera: remembersCamera ?? this.remembersCamera,
    lightsScreen: lightsScreen ?? this.lightsScreen,
    lightsTorch: lightsTorch ?? this.lightsTorch,
    keepsFlash: keepsFlash ?? this.keepsFlash,
    zoom: zoom == null ? this.zoom : zoom(),
    offersGrowingOutput: offersGrowingOutput ?? this.offersGrowingOutput,
  );
}
