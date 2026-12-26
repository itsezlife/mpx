import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_capture/src/voice/pcm_capture_hand.dart';
import 'package:mpx_core/mpx_core.dart';

/// A [PcmCaptureHand] whose sound a test gives: [speak] for a tone, [give] for
/// samples of its own.
final class FakePcmCaptureHand implements PcmCaptureHand {
  /// Creates a hand; [permission] is what the user said so far, and [answer]
  /// what they say when asked.
  FakePcmCaptureHand({
    this.permission = MicrophonePermission.granted,
    this.answer = MicrophonePermission.granted,
    this.microphones = const [
      MicrophoneDevice(id: 'built-in', name: 'Built-in', isDefault: true),
      MicrophoneDevice(id: 'headset', name: 'Headset'),
    ],
  });

  /// What the user said so far.
  MicrophonePermission permission;

  /// What the user says when asked.
  MicrophonePermission answer;

  /// The microphones there are.
  List<MicrophoneDevice> microphones;

  /// The error the next [open] fails with; used up by it.
  CaptureException? failNext;

  /// How often the user was asked.
  int asked = 0;

  /// What every [open] was called with, oldest first.
  final List<SoundInput> opened = [];

  FakePcmFeed? _feed;

  /// Whether a microphone is open.
  bool get isOpen => _feed != null;

  @override
  Future<MicrophonePermission> access() async => permission;

  @override
  Future<MicrophonePermission> requestAccess() async {
    if (permission != MicrophonePermission.undecided) return permission;
    asked++;
    return permission = answer;
  }

  @override
  Future<List<MicrophoneDevice>> devices() async =>
      List.unmodifiable(microphones);

  @override
  Future<FakePcmFeed> open({
    SoundInput input = const SoundInput.system(),
  }) async {
    if (isOpen) throw StateError('A microphone is open already.');
    if (permission != MicrophonePermission.granted) {
      throw const CapturePermissionDenied('no access to the microphone');
    }
    if (failNext case final error?) {
      failNext = null;
      throw error;
    }
    if (microphones.isEmpty) throw const CaptureFailed('no microphone');
    opened.add(input);
    return _feed = FakePcmFeed._(this, _deviceOf(input));
  }

  MicrophoneDevice _deviceOf(SoundInput input) => microphones.firstWhere(
    (device) => switch (input) {
      SoundInput$Device(:final id) => device.id == id,
      SoundInput$Headset() || SoundInput$System() => device.isDefault,
    },
    orElse: () => microphones.firstWhere(
      (device) => device.isDefault,
      orElse: () => microphones.first,
    ),
  );

  /// Lets the open microphone hear [samples]. Nothing without one.
  void give(Float32List samples) => _feed?._blocks.add(samples);

  /// Lets the open microphone hear a tone for [duration], in blocks of 20 ms.
  /// A peak is as high as [loudness], 0 to 1.
  void speak(Duration duration, {double loudness = 0.5}) {
    const second = OggOpusCodec.sampleRate;
    var left =
        duration.inMicroseconds * second ~/ Duration.microsecondsPerSecond;
    for (; left > 0; left -= OggOpusCodec.packetLength) {
      give(
        Float32List.fromList([
          for (var i = 0; i < math.min(left, OggOpusCodec.packetLength); i++)
            loudness * math.sin(2 * math.pi * 400 * i / second),
        ]),
      );
    }
  }

  /// Unplugs the open microphone.
  void loseDevice() {
    final feed = _feed;
    if (feed == null) return;
    microphones = [
      for (final device in microphones)
        if (device != feed.device) device,
    ];
    feed._blocks.addError(
      const CaptureFailed('unplugged', code: CaptureFailed.deviceLost),
    );
    feed._end();
  }
}

/// The open microphone of a [FakePcmCaptureHand].
final class FakePcmFeed implements PcmFeed {
  FakePcmFeed._(this._hand, this.device);

  final FakePcmCaptureHand _hand;
  final StreamController<Float32List> _blocks = StreamController();

  /// The microphone it is.
  final MicrophoneDevice device;

  @override
  Stream<Float32List> get blocks => _blocks.stream;

  @override
  Future<void> close() async => _end();

  void _end() {
    if (!identical(_hand._feed, this)) return;
    _hand._feed = null;
    unawaited(_blocks.close());
  }
}
