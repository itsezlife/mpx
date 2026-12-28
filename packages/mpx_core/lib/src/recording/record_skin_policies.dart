import 'package:mpx_core/src/recording/record_skin_policy.dart';
import 'package:mpx_core/src/sound/sound_policies.dart';

/// The [RecordSkinPolicy] of each platform.
abstract final class RecordSkinPolicies {
  /// The preset of [platform].
  static RecordSkinPolicy of(SoundPlatform platform) => switch (platform) {
    SoundPlatform.android => android,
    SoundPlatform.ios => ios,
    SoundPlatform.desktop => desktop,
    SoundPlatform.web => web,
  };

  /// Android: a few hints, most of them three times.
  static const RecordSkinPolicy android = RecordSkinPolicy(
    hints: {
      RecordHint.hold: null,
      RecordHint.lock: 3,
      RecordHint.pause: 3,
      RecordHint.viewOnce: 3,
      RecordHint.trim: 1,
    },
  );

  /// iOS: like Android, without the hint to lock.
  static const RecordSkinPolicy ios = RecordSkinPolicy(
    hints: {
      RecordHint.hold: null,
      RecordHint.pause: 3,
      RecordHint.viewOnce: null,
      RecordHint.trim: 1,
    },
  );

  /// The desktop: the kind is told each time it is switched, and the bar shows
  /// the preview.
  static const RecordSkinPolicy desktop = RecordSkinPolicy(
    previewInBar: true,
    hints: {RecordHint.kind: null, RecordHint.viewOnce: null},
  );

  /// The web: no hints.
  static const RecordSkinPolicy web = RecordSkinPolicy();
}
