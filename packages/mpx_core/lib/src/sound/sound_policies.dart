import 'package:mpx_core/src/sound/sound_arbitration_policy.dart';
import 'package:mpx_core/src/sound/sound_cell.dart';
import 'package:mpx_core/src/sound/sound_holding_policy.dart';
import 'package:mpx_core/src/sound/sound_inputs.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';
import 'package:mpx_core/src/sound/sound_output.dart';
import 'package:mpx_core/src/sound/sound_policy.dart';
import 'package:mpx_core/src/sound/sound_route_policy.dart';
import 'package:mpx_core/src/sound/sound_verdict.dart';

/// The platforms that have a preset of their own.
enum SoundPlatform {
  /// Android phones and tablets.
  android,

  /// iPhone and iPad.
  ios,

  /// macOS, Windows and Linux.
  desktop,

  /// A browser, on any device.
  web,
}

/// The presets: one [SoundPolicy] per platform, and one for an app that plays
/// only video.
///
/// Each is a plain value to start from: replace a cell with
/// [SoundArbitrationPolicy.withCell], a part with [SoundPolicy.copyWith], or
/// write another policy.
abstract final class SoundPolicies {
  /// The preset of [platform].
  static SoundPolicy of(SoundPlatform platform) => switch (platform) {
    SoundPlatform.android => android,
    SoundPlatform.ios => ios,
    SoundPlatform.desktop => desktop,
    SoundPlatform.web => web,
  };

  /// The preset of [platform] for an app that plays only video: a video that
  /// lost the sound for a while, or was asked to be quieter, pauses and comes
  /// back by itself.
  static SoundPolicy videoOnly(SoundPlatform platform) {
    final policy = of(platform);
    var arbitration = policy.arbitration;
    for (final MapEntry(key: arriving, value: cell) in _videoOnly.entries) {
      arbitration = arbitration.withCell(arriving, SoundKind.videoSound, cell);
    }
    return policy.copyWith(arbitration: arbitration);
  }

  /// Android's: a message sets the music aside and leaves it paused; a recording
  /// pauses what plays and gives it back.
  static const SoundPolicy android = SoundPolicy(
    arbitration: SoundArbitrationPolicy(
      table: _android,
      stances: {
        SoundKind.music: SoundStanceRule(SoundStance.take),
        SoundKind.voiceMessage: _messageStance,
        SoundKind.roundMessage: _messageStance,
        SoundKind.voiceRecording: _recordingStance,
        SoundKind.roundRecording: _recordingStance,
        SoundKind.call: SoundStanceRule(SoundStance.takeBriefly),
      },
    ),
    routes: SoundRoutePolicy(
      headsetInputSwitch: SoundSwitch.headsetMicrophone,
      nearKinds: {
        SoundKind.voiceMessage: SoundSwitch.raiseToListen,
        SoundKind.roundMessage: SoundSwitch.raiseToListen,
        SoundKind.voiceRecording: SoundSwitch.raiseToRecord,
      },
      restartsUnder: Duration(seconds: 1),
      raiseStarts: _raiseStarts,
    ),
    switches: {
      SoundSwitch.pauseWhileRecording: true,
      SoundSwitch.raiseToListen: true,
    },
  );

  /// iOS's: one holder at a time, nothing comes back by itself, and the
  /// platform rests where short sounds mix.
  static const SoundPolicy ios = SoundPolicy(
    arbitration: SoundArbitrationPolicy(
      table: _ios,
      stances: {
        SoundKind.videoSound: SoundStanceRule(SoundStance.take),
        SoundKind.voiceMessage: SoundStanceRule(SoundStance.take),
        SoundKind.roundMessage: SoundStanceRule(SoundStance.take),
        SoundKind.music: SoundStanceRule(SoundStance.take),
        SoundKind.voiceRecording: SoundStanceRule(SoundStance.take),
        SoundKind.roundRecording: SoundStanceRule(
          SoundStance.take,
          input: SoundSwitch.pauseWhileRecording,
          whenOff: SoundStance.mix,
        ),
        SoundKind.recordedPreview: SoundStanceRule(SoundStance.take),
      },
      dictation: SoundKind.voiceRecording,
    ),
    holding: SoundHoldingPolicy(
      releaseAfterPlayback: Duration(seconds: 1),
      resting: SoundResting.ambient,
      reapplyAfterReset: Duration(seconds: 1),
    ),
    routes: SoundRoutePolicy(
      output: SoundOutput.speakerUnlessHeadset(),
      input: SoundInput.headset(),
      nearKinds: {
        SoundKind.voiceMessage: SoundSwitch.raiseToListen,
        SoundKind.roundMessage: SoundSwitch.raiseToListen,
        SoundKind.voiceRecording: SoundSwitch.raiseToRecord,
      },
      restartsUnder: Duration(milliseconds: 1500),
      earGain: 5,
      raiseStarts: _raiseStarts,
      playsAtEar: true,
    ),
    switches: {
      SoundSwitch.pauseWhileRecording: true,
      SoundSwitch.raiseToListen: true,
      SoundSwitch.raiseToRecord: true,
    },
  );

  /// The desktop's: music goes on quietly under a message, other apps are left
  /// alone, and a recording pauses what plays and gives it back.
  static const SoundPolicy desktop = SoundPolicy(
    arbitration: SoundArbitrationPolicy(
      table: _desktop,
      dictation: SoundKind.voiceRecording,
    ),
    holding: SoundHoldingPolicy(
      holdsWhilePaused: false,
      releaseAfterPlayback: _fade,
      releaseAfterCapture: _fade,
    ),
    routes: SoundRoutePolicy(
      followsChosenOutput: true,
      followsChosenInput: true,
    ),
  );

  /// The browser's, at any width: a message replaces the music, and a start
  /// pauses the app's other tabs.
  static const SoundPolicy web = SoundPolicy(
    arbitration: SoundArbitrationPolicy(
      table: _web,
      pausesOtherTabs: true,
      dictation: SoundKind.voiceRecording,
    ),
    routes: SoundRoutePolicy(followsChosenInput: true),
  );

  static const Set<SoundSwitch> _raiseStarts = {
    SoundSwitch.raiseToListen,
    SoundSwitch.raiseToRecord,
  };

  static const Duration _fade = Duration(milliseconds: 500);

  static const SoundStanceRule _messageStance = SoundStanceRule(
    SoundStance.take,
    input: SoundSwitch.pauseOthersForMessages,
    whenOff: SoundStance.duckOthers,
    atEar: SoundStance.take,
  );
  static const SoundStanceRule _recordingStance = SoundStanceRule(
    SoundStance.takeBriefly,
    input: SoundSwitch.pauseWhileRecording,
    whenOff: SoundStance.mix,
  );

  static const SoundCell _pause = SoundCell.pause();
  static const SoundCell _pauseThenPlay = SoundCell.pause(
    SoundAfter.comesBackPlaying,
  );
  static const SoundCell _pauseThenBack = SoundCell.pause(
    SoundAfter.comesBackPaused,
  );
  static const SoundCell _pauseIfSet = SoundCell.when(
    SoundSwitch.pauseWhileRecording,
    on: _pause,
    off: SoundCell.beside(),
  );
  static const SoundCell _pauseThenPlayIfSet = SoundCell.when(
    SoundSwitch.pauseWhileRecording,
    on: _pauseThenPlay,
    off: SoundCell.beside(),
  );
  static const SoundCell _underNotice = SoundCell.duck(
    0.2,
    down: Duration(milliseconds: 150),
    up: _fade,
  );
  static const SoundCell _microphoneTaken = SoundCell.refuse(
    SoundRefusal.microphoneTaken,
  );
  static const SoundCell _callInProgress = SoundCell.refuse(
    SoundRefusal.callInProgress,
  );

  static const Map<SoundArrival, SoundCell> _videoOnly = {
    SoundKind.videoSound: _pause,
    SoundSystemEvent.interruption: _pauseThenPlay,
    SoundSystemEvent.lostForGood: _pause,
    SoundSystemEvent.lostBriefly: _pauseThenPlay,
    SoundSystemEvent.duckRequest: _pauseThenPlay,
    SoundSystemEvent.outputGone: _pause,
  };

  // What a table does not name goes on beside.

  static const SoundTable _android = {
    SoundKind.videoSound: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: _pauseThenPlay,
      SoundKind.roundMessage: _pause,
      SoundKind.music: _pauseThenPlay,
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.recordedPreview: _pause,
    },
    SoundKind.voiceMessage: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: SoundCell.stop(),
      SoundKind.roundMessage: SoundCell.stop(),
      SoundKind.music: _pauseThenBack,
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.recordedPreview: _pause,
    },
    SoundKind.roundMessage: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: SoundCell.stop(),
      SoundKind.roundMessage: SoundCell.stop(),
      SoundKind.music: _pauseThenBack,
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.recordedPreview: _pause,
    },
    SoundKind.music: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: SoundCell.stop(),
      SoundKind.roundMessage: SoundCell.stop(),
      SoundKind.music: SoundCell.stop(),
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.recordedPreview: _pause,
    },
    SoundKind.voiceRecording: {
      SoundKind.videoSound: _pauseThenPlayIfSet,
      SoundKind.voiceMessage: _pauseThenPlayIfSet,
      SoundKind.roundMessage: _pauseThenPlayIfSet,
      SoundKind.music: _pauseThenPlayIfSet,
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.recordedPreview: _pause,
      SoundKind.call: _callInProgress,
    },
    SoundKind.roundRecording: {
      SoundKind.videoSound: _pauseThenPlayIfSet,
      SoundKind.voiceMessage: _pauseThenPlayIfSet,
      SoundKind.roundMessage: _pauseThenPlayIfSet,
      SoundKind.music: _pauseThenPlayIfSet,
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.recordedPreview: _pause,
      SoundKind.call: _callInProgress,
    },
    SoundKind.recordedPreview: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: _pause,
      SoundKind.roundMessage: _pause,
      SoundKind.music: _pause,
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.recordedPreview: SoundCell.stop(),
    },
    SoundKind.shortSound: {
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
    },
    SoundKind.notificationSound: {
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.call: _callInProgress,
    },
    SoundKind.call: {
      SoundKind.videoSound: _pauseThenPlay,
      SoundKind.voiceMessage: _pauseThenPlay,
      SoundKind.roundMessage: _pauseThenPlay,
      SoundKind.music: _pauseThenPlay,
      SoundKind.voiceRecording: SoundCell.stop(),
      SoundKind.roundRecording: SoundCell.stop(),
      SoundKind.recordedPreview: _pause,
      SoundKind.call: _callInProgress,
    },
    SoundSystemEvent.interruption: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: _pause,
      SoundKind.roundMessage: _pause,
      SoundKind.music: _pause,
      SoundKind.voiceRecording: SoundCell.stop(),
      SoundKind.roundRecording: SoundCell.stop(),
      SoundKind.recordedPreview: _pause,
    },
    SoundSystemEvent.lostForGood: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: _pause,
      SoundKind.roundMessage: _pause,
      SoundKind.music: _pause,
      SoundKind.recordedPreview: _pause,
    },
    SoundSystemEvent.lostBriefly: {
      SoundKind.videoSound: _pauseThenPlay,
      SoundKind.voiceMessage: _pauseThenPlay,
      SoundKind.roundMessage: _pauseThenPlay,
      SoundKind.music: _pauseThenPlay,
      SoundKind.recordedPreview: _pause,
    },
    SoundSystemEvent.duckRequest: {
      SoundKind.videoSound: SoundCell.duck(0.2),
      SoundKind.voiceMessage: SoundCell.duck(0.2),
      SoundKind.roundMessage: SoundCell.duck(0.2),
      SoundKind.music: SoundCell.duck(0.2),
      SoundKind.recordedPreview: SoundCell.duck(0.2),
    },
    SoundSystemEvent.outputGone: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: _pause,
      SoundKind.roundMessage: _pause,
      SoundKind.music: _pause,
      SoundKind.recordedPreview: _pause,
    },
  };

  static const SoundTable _ios = {
    SoundKind.videoSound: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: _pause,
      SoundKind.roundMessage: _pause,
      SoundKind.music: _pause,
      SoundKind.voiceRecording: SoundCell.stop(),
      SoundKind.roundRecording: SoundCell.stop(),
      SoundKind.recordedPreview: _pause,
      SoundKind.call: SoundCell.wait(),
    },
    SoundKind.voiceMessage: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: SoundCell.stop(),
      SoundKind.roundMessage: SoundCell.stop(),
      SoundKind.music: _pause,
      SoundKind.voiceRecording: SoundCell.stop(),
      SoundKind.roundRecording: SoundCell.stop(),
      SoundKind.recordedPreview: _pause,
      SoundKind.call: SoundCell.wait(),
    },
    SoundKind.roundMessage: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: SoundCell.stop(),
      SoundKind.roundMessage: SoundCell.stop(),
      SoundKind.music: _pause,
      SoundKind.voiceRecording: SoundCell.stop(),
      SoundKind.roundRecording: SoundCell.stop(),
      SoundKind.recordedPreview: _pause,
      SoundKind.call: SoundCell.wait(),
    },
    SoundKind.music: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: SoundCell.stop(),
      SoundKind.roundMessage: SoundCell.stop(),
      SoundKind.music: SoundCell.stop(),
      SoundKind.voiceRecording: SoundCell.stop(),
      SoundKind.roundRecording: SoundCell.stop(),
      SoundKind.recordedPreview: _pause,
      SoundKind.call: SoundCell.wait(),
    },
    SoundKind.voiceRecording: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: _pause,
      SoundKind.roundMessage: _pause,
      SoundKind.music: _pause,
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.recordedPreview: _pause,
      SoundKind.call: _callInProgress,
    },
    SoundKind.roundRecording: {
      SoundKind.videoSound: _pauseIfSet,
      SoundKind.voiceMessage: _pauseIfSet,
      SoundKind.roundMessage: _pauseIfSet,
      SoundKind.music: _pauseIfSet,
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.recordedPreview: _pause,
      SoundKind.call: _callInProgress,
    },
    SoundKind.recordedPreview: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: _pause,
      SoundKind.roundMessage: _pause,
      SoundKind.music: _pause,
      SoundKind.voiceRecording: SoundCell.stop(),
      SoundKind.roundRecording: SoundCell.stop(),
      SoundKind.recordedPreview: SoundCell.stop(),
      SoundKind.call: SoundCell.wait(),
    },
    SoundKind.notificationSound: {
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.call: _callInProgress,
    },
    SoundKind.call: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: _pause,
      SoundKind.roundMessage: _pause,
      SoundKind.music: _pause,
      SoundKind.voiceRecording: SoundCell.stop(),
      SoundKind.roundRecording: SoundCell.stop(),
      SoundKind.recordedPreview: _pause,
      SoundKind.call: _callInProgress,
    },
    SoundSystemEvent.interruption: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: _pause,
      SoundKind.roundMessage: _pause,
      SoundKind.music: _pause,
      SoundKind.voiceRecording: SoundCell.stop(),
      SoundKind.roundRecording: SoundCell.stop(),
      SoundKind.recordedPreview: _pause,
    },
    SoundSystemEvent.lostForGood: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: _pause,
      SoundKind.roundMessage: _pause,
      SoundKind.music: _pause,
      SoundKind.voiceRecording: SoundCell.stop(),
      SoundKind.roundRecording: SoundCell.stop(),
      SoundKind.recordedPreview: _pause,
    },
    SoundSystemEvent.lostBriefly: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: _pause,
      SoundKind.roundMessage: _pause,
      SoundKind.music: _pause,
      SoundKind.voiceRecording: SoundCell.stop(),
      SoundKind.roundRecording: SoundCell.stop(),
      SoundKind.recordedPreview: _pause,
    },
    SoundSystemEvent.outputGone: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: _pause,
      SoundKind.roundMessage: _pause,
      SoundKind.music: _pause,
      SoundKind.recordedPreview: _pause,
    },
  };

  static const SoundTable _desktop = {
    SoundKind.videoSound: {
      SoundKind.videoSound: SoundCell.stop(),
      SoundKind.voiceMessage: _pause,
      SoundKind.roundMessage: _pause,
      SoundKind.music: _pause,
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.recordedPreview: _pause,
    },
    SoundKind.voiceMessage: {
      SoundKind.voiceMessage: SoundCell.stop(fade: _fade),
      SoundKind.roundMessage: SoundCell.stop(fade: _fade),
      SoundKind.music: SoundCell.duck(0.05, down: _fade, up: _fade),
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.recordedPreview: SoundCell.stop(fade: _fade),
    },
    SoundKind.roundMessage: {
      SoundKind.voiceMessage: SoundCell.stop(fade: _fade),
      SoundKind.roundMessage: SoundCell.stop(fade: _fade),
      SoundKind.music: SoundCell.duck(0.05, down: _fade, up: _fade),
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.recordedPreview: SoundCell.stop(fade: _fade),
    },
    SoundKind.music: {
      SoundKind.voiceMessage: SoundCell.enterDucked(
        0.05,
        down: _fade,
        up: _fade,
      ),
      SoundKind.roundMessage: SoundCell.enterDucked(
        0.05,
        down: _fade,
        up: _fade,
      ),
      SoundKind.music: SoundCell.stop(fade: _fade),
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.recordedPreview: SoundCell.enterDucked(
        0.05,
        down: _fade,
        up: _fade,
      ),
    },
    SoundKind.voiceRecording: {
      SoundKind.videoSound: _pauseThenPlay,
      SoundKind.voiceMessage: _pauseThenPlay,
      SoundKind.roundMessage: _pauseThenPlay,
      SoundKind.music: _pauseThenPlay,
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.recordedPreview: _pause,
      SoundKind.call: _callInProgress,
    },
    SoundKind.roundRecording: {
      SoundKind.videoSound: _pauseThenPlay,
      SoundKind.voiceMessage: _pauseThenPlay,
      SoundKind.roundMessage: _pauseThenPlay,
      SoundKind.music: _pauseThenPlay,
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.recordedPreview: _pause,
      SoundKind.call: _callInProgress,
    },
    SoundKind.recordedPreview: {
      SoundKind.voiceMessage: SoundCell.stop(fade: _fade),
      SoundKind.roundMessage: SoundCell.stop(fade: _fade),
      SoundKind.music: SoundCell.duck(0.05, down: _fade, up: _fade),
      SoundKind.recordedPreview: SoundCell.stop(fade: _fade),
    },
    SoundKind.shortSound: {
      SoundKind.voiceMessage: _underNotice,
      SoundKind.roundMessage: _underNotice,
      SoundKind.music: _underNotice,
      SoundKind.recordedPreview: _underNotice,
    },
    SoundKind.notificationSound: {
      SoundKind.voiceMessage: _underNotice,
      SoundKind.roundMessage: _underNotice,
      SoundKind.music: _underNotice,
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.recordedPreview: _underNotice,
      SoundKind.call: _callInProgress,
    },
    SoundKind.call: {
      SoundKind.videoSound: _pauseThenPlay,
      SoundKind.voiceMessage: _pauseThenPlay,
      SoundKind.roundMessage: _pauseThenPlay,
      SoundKind.music: _pauseThenPlay,
      SoundKind.voiceRecording: SoundCell.stop(),
      SoundKind.roundRecording: SoundCell.stop(),
      SoundKind.recordedPreview: _pauseThenPlay,
      SoundKind.call: _callInProgress,
    },
  };

  static const SoundTable _web = {
    SoundKind.videoSound: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: _pauseThenPlay,
      SoundKind.roundMessage: _pauseThenPlay,
      SoundKind.music: _pauseThenPlay,
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
    },
    SoundKind.voiceMessage: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: SoundCell.stop(),
      SoundKind.roundMessage: SoundCell.stop(),
      SoundKind.music: SoundCell.stop(),
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
    },
    SoundKind.roundMessage: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: SoundCell.stop(),
      SoundKind.roundMessage: SoundCell.stop(),
      SoundKind.music: SoundCell.stop(),
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
    },
    SoundKind.music: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: SoundCell.stop(),
      SoundKind.roundMessage: SoundCell.stop(),
      SoundKind.music: SoundCell.stop(),
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
    },
    SoundKind.voiceRecording: {
      SoundKind.videoSound: _pauseThenPlay,
      SoundKind.voiceMessage: _pauseThenPlay,
      SoundKind.roundMessage: _pauseThenPlay,
      SoundKind.music: _pauseThenPlay,
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.call: _callInProgress,
    },
    SoundKind.roundRecording: {
      SoundKind.videoSound: _pauseThenPlay,
      SoundKind.voiceMessage: _pauseThenPlay,
      SoundKind.roundMessage: _pauseThenPlay,
      SoundKind.music: _pauseThenPlay,
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.call: _callInProgress,
    },
    SoundKind.recordedPreview: {SoundKind.recordedPreview: SoundCell.stop()},
    SoundKind.notificationSound: {
      SoundKind.voiceRecording: _microphoneTaken,
      SoundKind.roundRecording: _microphoneTaken,
      SoundKind.call: _callInProgress,
    },
    SoundKind.call: {
      SoundKind.voiceRecording: SoundCell.stop(),
      SoundKind.roundRecording: SoundCell.stop(),
      SoundKind.call: _callInProgress,
    },
    SoundSystemEvent.lostForGood: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: _pause,
      SoundKind.roundMessage: _pause,
      SoundKind.music: _pause,
      SoundKind.recordedPreview: _pause,
    },
    SoundSystemEvent.lostBriefly: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: _pause,
      SoundKind.roundMessage: _pause,
      SoundKind.music: _pause,
      SoundKind.recordedPreview: _pause,
    },
    SoundSystemEvent.anotherTab: {
      SoundKind.videoSound: _pause,
      SoundKind.voiceMessage: _pause,
      SoundKind.roundMessage: _pause,
      SoundKind.music: _pause,
    },
  };
}
