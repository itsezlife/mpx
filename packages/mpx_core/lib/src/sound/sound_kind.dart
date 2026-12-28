/// What arrives at the arbiter and may change what the holders do: a claim of
/// a [SoundKind], or a [SoundSystemEvent] the platform reported. Both enter
/// the arbitration table the same way.
sealed class SoundArrival {}

/// What a claim is for. The arbiter decides by the kind alone; it never
/// learns who filed the claim.
enum SoundKind implements SoundArrival {
  /// A video with sound (a viewer, a feed). A silent video files no claim.
  videoSound,

  /// A recorded voice being played.
  voiceMessage,

  /// A recorded round video being played with sound.
  roundMessage,

  /// A music or other audio file.
  music,

  /// A voice being recorded.
  voiceRecording,

  /// A round video being recorded.
  roundRecording,

  /// A take being heard before it is sent.
  recordedPreview,

  /// A short interface sound. A passing claim.
  shortSound,

  /// The sound of a notice shown inside the app. A passing claim.
  notificationSound,

  /// A call. Filed by a host that has calls.
  call;

  /// Whether a claim of this kind is passing: it never displaces a holder,
  /// never becomes one and never changes what a holder set up.
  bool get isPassing => switch (this) {
    shortSound || notificationSound => true,
    _ => false,
  };

  /// Whether it records.
  bool get isRecording => switch (this) {
    voiceRecording || roundRecording => true,
    _ => false,
  };

  /// Whether it takes the microphone unless its claim says otherwise.
  bool get usesMicrophone => isRecording || this == call;

  /// The kinds that can hold the sound, in table order.
  static const List<SoundKind> holding = [
    videoSound,
    voiceMessage,
    roundMessage,
    music,
    voiceRecording,
    roundRecording,
    recordedPreview,
    call,
  ];
}

/// Something outside the app's own claims that changes who may sound, in one
/// vocabulary for every platform. A platform without a notion of one never
/// reports it.
enum SoundSystemEvent implements SoundArrival {
  /// The system interrupts the app's sound: a phone call, an alarm. Lasts
  /// until its end is reported.
  interruption,

  /// Another app took the sound for good.
  lostForGood,

  /// Another app takes the sound for a while. Lasts until its end is
  /// reported.
  lostBriefly,

  /// Another app asks for quieter sound for a while. Lasts until its end is
  /// reported.
  duckRequest,

  /// The output in use went away: a headset pulled, a device unplugged.
  outputGone,

  /// The platform's sound service was lost and is back; everything set up in
  /// it is gone.
  servicesReset,

  /// Another app plays. Lasts until its end is reported. It takes nothing by
  /// itself.
  anotherApp,

  /// Another window or tab of the same app started to play or record.
  anotherTab;

  /// Whether it lasts until its end is reported; the others are over as soon
  /// as they are told.
  bool get isLasting => switch (this) {
    interruption || lostBriefly || duckRequest || anotherApp => true,
    lostForGood || outputGone || servicesReset || anotherTab => false,
  };

  /// Whether the platform's sound is no longer the app's once it happened: it
  /// has to be asked for again, and only for a claim that wants to sound.
  bool get takesSound => switch (this) {
    interruption || lostForGood || lostBriefly || anotherTab => true,
    duckRequest || outputGone || servicesReset || anotherApp => false,
  };
}
