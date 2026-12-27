import 'dart:async';

import 'package:mpx_capture/src/round/round_record_policy.dart';
import 'package:mpx_capture/src/round/round_video_recorder.dart';

/// Where the app keeps which camera round videos were last recorded with: one
/// for the whole app, over its restarts.
///
/// It is asked and told only where [RoundRecordPolicy.remembersCamera] is on.
abstract interface class RoundCameraMemory {
  /// The camera kept, or null when none is.
  Future<CameraFacing?> read();

  /// Keeps [camera].
  Future<void> write(CameraFacing camera);
}

/// Which camera a session's next round video starts with.
///
/// It asks [RoundCameraMemory] once and knows the rest itself. A memory that
/// fails costs what it had, never a recording.
final class RoundCameraChoice {
  /// The choice by [policy], kept in [memory] over restarts where there is
  /// one.
  RoundCameraChoice(this.policy, [this._memory]);

  /// The rules; its config has the camera to start with while none is known.
  final RoundRecordPolicy policy;

  final RoundCameraMemory? _memory;
  CameraFacing? _last;
  late final Future<void> _reading = _read();
  Future<void> _writing = Future<void>.value();

  /// The [policy] with the camera to start with.
  Future<RoundRecordPolicy> next() async {
    if (!policy.remembersCamera) return policy;
    await _reading;
    return policy.copyWith(config: policy.config.withCamera(_last));
  }

  /// A round video is recorded with [camera] now.
  void use(CameraFacing camera) {
    if (!policy.remembersCamera || camera == _last) return;
    _last = camera;
    _writing = _writing.then((_) async {
      try {
        await _memory?.write(camera);
      } on Object {
        // This session has it.
      }
    });
  }

  Future<void> _read() async {
    try {
      _last ??= await _memory?.read();
    } on Object {
      // As if none was kept.
    }
  }
}
