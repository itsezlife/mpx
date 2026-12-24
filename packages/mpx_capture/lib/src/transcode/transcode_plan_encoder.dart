import 'dart:convert';

import 'package:mpx_capture/src/transcode/transcode_plan.dart';

/// Writes a [TranscodePlan] as the flat map a native transcoder reads.
///
/// ## Format
///
/// Always there:
///
/// | key | type | meaning |
/// | --- | --- | --- |
/// | `width`, `height` | int | the output frame as displayed, both even unless `passthrough` |
/// | `videoBitrate`, `audioBitrate` | int | bits per second |
/// | `audioChannels` | int | 1 or 2 |
/// | `passthrough` | bool | copy the samples, encode nothing |
/// | `durationUs` | int | how long the output plays: what progress is measured against |
/// | `edited` | bool | whether any key below is there |
///
/// Only when it applies; an absent key changes nothing:
///
/// | key | type | meaning |
/// | --- | --- | --- |
/// | `startUs`, `endUs` | int | the range of the source that plays, together |
/// | `muted` | bool | true: leave the sound out |
/// | `tone` | Float64List | the 17 colour numbers, `VideoTone.values` |
/// | `toneCurves` | Uint8List | the table of the curves, `VideoTone.curves`; only beside `tone` |
/// | `overlay` | String | path of the image to lay over the frame |
/// | `moving` | List of maps | the loops to lay over that, the lowest first; the keys of each are below |
/// | `movingOffsetUs` | int | how long those have played in the first frame; only in an excerpt that begins later than the whole |
/// | `overlayAbove` | String | path of the image to lay over those |
/// | `picture` | String | path of the image every frame begins as; `source` is then not read |
/// | `cropCenterX`, `cropCenterY` | double | centre of the kept rectangle |
/// | `cropWidth`, `cropHeight` | double | its size |
/// | `cropAngle` | double | the free turn of the picture, degrees clockwise |
/// | `quarterTurns` | int | 0 to 3, clockwise |
/// | `mirrored` | bool | flipped left to right |
/// | `frameRate` | double | the most frames a second |
///
/// The seven geometry keys (`cropCenterX` to `mirrored`) come together. They
/// are in pixels of the upright source, the size `probe` reported, y down.
///
/// Each of `moving`, all keys always there, in the same pixels:
///
/// | key | type | meaning |
/// | --- | --- | --- |
/// | `path` | String | the file, a frame loop (`mpx_core`, `FrameLoop`) |
/// | `periodUs` | int | when it begins again |
/// | `frameRate` | int | its frames a second |
/// | `centerX`, `centerY` | double | the middle of its box |
/// | `width`, `height` | double | the size of the box, which a frame fills |
/// | `angle` | double | the turn of the box about its middle, degrees clockwise |
/// | `mirrored` | bool | the frame flipped left to right before the turn |
///
/// ## What a transcoder does with it
///
/// With `passthrough` only the range and `muted` can be set: the samples of
/// that range are copied. `startUs` is then 0: a cut start is encoded.
///
/// Otherwise each output frame is made from a source frame in this order:
///
/// 1. upright: the track's own rotation applied;
/// 2. SDR BT.709, an HDR source tone-mapped down;
/// 3. its colours changed by `tone` and `toneCurves`, as `VideoTone`
///    (`mpx_core`) says; a vignette is measured over the whole upright frame,
///    not over what is kept of it;
/// 4. the overlay over it, its own colours unchanged, scaled to the whole
///    upright frame, whatever its own resolution; it is a PNG with straight
///    alpha;
/// 5. each of `moving` over that, premultiplied, at the frame that
///    `FrameLoop.frameAt` gives for the time of the output frame, 0 for the
///    first, plus `movingOffsetUs`; then `overlayAbove`, as in 4;
/// 6. turned by `cropAngle` about the kept rectangle's centre;
/// 7. cut to that rectangle;
/// 8. `mirrored`;
/// 9. turned by `quarterTurns`;
/// 10. scaled to `width` by `height`.
///
/// The first frame is the one shown at `startUs`, at time 0. Frames keep the
/// source's timing while it has no more than `frameRate` a second.
///
/// With `picture` steps 1 to 4 have been done: every frame begins as that
/// image, which is upright and opaque and whose size is the source's for the
/// pixels above. Frame i is at i / `frameRate`, for as long as that is before
/// `durationUs`, and there is no sound.
///
/// A native side that does not read the edit keys must never see a plan with
/// `edited` set: it would send the video as if it had not been edited.
/// `PlatformTranscoder` refuses such a plan on those platforms.
final class TranscodePlanEncoder
    extends Converter<TranscodePlan, Map<String, Object?>> {
  /// Creates the encoder.
  const TranscodePlanEncoder();

  @override
  Map<String, Object?> convert(TranscodePlan input) {
    final compression = input.compression;
    return {
      _Key.width: compression.size.width,
      _Key.height: compression.size.height,
      _Key.videoBitrate: compression.videoBitrate,
      _Key.audioBitrate: compression.audioBitrate,
      _Key.audioChannels: compression.audioChannels,
      _Key.passthrough: compression.passthrough,
      _Key.durationUs: input.duration.inMicroseconds,
      _Key.edited: input.isEdited,
      if (input.trim case final trim?) ...{
        _Key.startUs: trim.start.inMicroseconds,
        _Key.endUs: trim.end.inMicroseconds,
      },
      if (input.muted) _Key.muted: true,
      _Key.tone: ?input.tone?.values,
      _Key.toneCurves: ?input.tone?.curves,
      _Key.overlay: ?input.overlayPath,
      if (input.moving.isNotEmpty)
        _Key.moving: [
          for (final overlay in input.moving)
            <String, Object?>{
              _Key.path: overlay.path,
              _Key.periodUs: overlay.period.inMicroseconds,
              _Key.frameRate: overlay.frameRate,
              _Key.centerX: overlay.center.x,
              _Key.centerY: overlay.center.y,
              _Key.width: overlay.size.width,
              _Key.height: overlay.size.height,
              _Key.angle: overlay.angle.degrees,
              _Key.mirrored: overlay.mirrored,
            },
        ],
      if (input.movingOffset > Duration.zero)
        _Key.movingOffsetUs: input.movingOffset.inMicroseconds,
      _Key.overlayAbove: ?input.overlayAbovePath,
      _Key.picture: ?input.picturePath,
      if (input.geometry case final geometry?) ...{
        _Key.cropCenterX: geometry.center.x,
        _Key.cropCenterY: geometry.center.y,
        _Key.cropWidth: geometry.size.width,
        _Key.cropHeight: geometry.size.height,
        _Key.cropAngle: geometry.angle.degrees,
        _Key.quarterTurns: geometry.quarterTurns,
        _Key.mirrored: geometry.mirrored,
      },
      _Key.frameRate: ?input.frameRate,
    };
  }
}

abstract final class _Key {
  static const String width = 'width';
  static const String height = 'height';
  static const String videoBitrate = 'videoBitrate';
  static const String audioBitrate = 'audioBitrate';
  static const String audioChannels = 'audioChannels';
  static const String passthrough = 'passthrough';
  static const String durationUs = 'durationUs';
  static const String edited = 'edited';
  static const String startUs = 'startUs';
  static const String endUs = 'endUs';
  static const String muted = 'muted';
  static const String tone = 'tone';
  static const String toneCurves = 'toneCurves';
  static const String overlay = 'overlay';
  static const String moving = 'moving';
  static const String movingOffsetUs = 'movingOffsetUs';
  static const String overlayAbove = 'overlayAbove';
  static const String picture = 'picture';
  static const String cropCenterX = 'cropCenterX';
  static const String cropCenterY = 'cropCenterY';
  static const String cropWidth = 'cropWidth';
  static const String cropHeight = 'cropHeight';
  static const String cropAngle = 'cropAngle';
  static const String quarterTurns = 'quarterTurns';
  static const String mirrored = 'mirrored';
  static const String frameRate = 'frameRate';

  // A loop, beside what it shares with the frame.
  static const String path = 'path';
  static const String periodUs = 'periodUs';
  static const String centerX = 'centerX';
  static const String centerY = 'centerY';
  static const String angle = 'angle';
}
