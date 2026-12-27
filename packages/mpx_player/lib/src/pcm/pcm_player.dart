import 'dart:async';
import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:meta/meta.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/pcm/pcm_symbols.dart';

/// Plays one sound file whose samples native code reads, where the system's
/// player cannot open it, or there is none.
///
/// Reading, stretching and the output are native and go on while Dart is
/// busy. A position counts samples of one channel at
/// [OggOpusCodec.sampleRate].
final class PcmPlayer implements Finalizable {
  PcmPlayer._(this._handle, this._port, this.length) {
    _finalizer.attach(this, _handle.cast(), detach: this);
    _port.handler = _heard;
  }

  /// Opens a player at the start of [file], which is its own from now on, over
  /// an [output] of its own, on iOS and macOS ([hasOutput]).
  factory PcmPlayer.open(
    NativeSoundFile file, {
    PcmOutput output = const PcmOutput(),
  }) => PcmPlayer._open(file, output, output._kind);

  /// Opens a player that has no output: whoever is handed [openTap] and
  /// [reader] takes its sound, as `mpx_core`'s sound device layer does.
  factory PcmPlayer.pulled(NativeSoundFile file) =>
      PcmPlayer._open(file, const PcmOutput(), PcmOutputNumber.none);

  factory PcmPlayer._open(NativeSoundFile file, PcmOutput output, int kind) {
    final port = RawReceivePort(null, 'mpx_player PCM player');
    final handle = using((arena) {
      final struct = arena<PcmFileStruct>();
      struct.ref
        ..user = Pointer.fromAddress(file.user)
        ..read = Pointer.fromAddress(file.read)
        ..seek = Pointer.fromAddress(file.seek)
        ..close = Pointer.fromAddress(file.close)
        ..channels = file.channels
        ..length = file.length;
      final setup = arena<PcmSetupStruct>();
      setup.ref
        ..kind = kind
        ..isMuted = output.isMuted ? 1 : 0
        ..limit = output.limit.inMilliseconds
        ..closesAfter = output.closesAfter.inMilliseconds
        ..latency = output.latency.inMilliseconds
        ..device = _text(output.device, arena);
      return pcmPlayerCreate(
        struct,
        setup,
        NativeApi.postCObject,
        port.sendPort.nativePort,
      );
    });
    if (handle == nullptr) {
      port.close();
      throw StateError('no memory or no thread for a player');
    }
    return PcmPlayer._(handle, port, file.length);
  }

  /// A file of [samples] a test has drawn, each reading of which takes
  /// [readsIn]. It cannot be read from the sample [breaksAt] on. Of one that
  /// [arrives] nothing is there until [land].
  @visibleForTesting
  static NativeSoundFile drawn(
    Float32List samples, {
    int channels = 1,
    Duration readsIn = Duration.zero,
    int? breaksAt,
    bool arrives = false,
  }) => using((arena) {
    final data = arena<Float>(samples.isEmpty ? 1 : samples.length);
    data.asTypedList(samples.length).setAll(0, samples);
    final file = arena<PcmFileStruct>();
    final length = samples.length ~/ channels;
    if (pcmFileDraw(
          data,
          length,
          channels,
          readsIn.inMicroseconds,
          breaksAt ?? length + 1,
          arrives ? 1 : 0,
          file,
        ) ==
        0) {
      throw StateError('no memory');
    }
    return _described(file.ref);
  });

  /// A file of [bytes] that are nothing but its samples, 32-bit floats.
  @visibleForTesting
  static NativeSoundFile bare(NativeSoundBytes bytes, {int channels = 1}) =>
      using((arena) {
        final struct = arena<PcmBytesStruct>();
        struct.ref
          ..user = Pointer.fromAddress(bytes.user)
          ..read = Pointer.fromAddress(bytes.read)
          ..close = Pointer.fromAddress(bytes.close)
          ..length = bytes.length;
        final file = arena<PcmFileStruct>();
        if (pcmFileBare(struct, channels, file) == 0) {
          throw StateError('no memory');
        }
        return _described(file.ref);
      });

  static NativeSoundFile _described(PcmFileStruct file) => NativeSoundFile(
    user: file.user.address,
    read: file.read.address,
    seek: file.seek.address,
    close: file.close.address,
    channels: file.channels,
    length: file.length,
  );

  /// Has the samples of a [drawn] file from [start] up to [end] be there; not
  /// once its player is disposed, which [landed] is told of it.
  @visibleForTesting
  static void land(NativeSoundFile file, int start, [int? end]) =>
      pcmFileLand(Pointer.fromAddress(file.user), start, end ?? file.length);

  /// Whether a player can have an output of its own ([PcmPlayer.open]).
  static final bool hasOutput = Platform.isIOS || Platform.isMacOS;

  /// Whether the app has the native side: not on Android, whose own player
  /// opens everything.
  static bool get isAvailable {
    if (Platform.isAndroid) return false;
    try {
      return pcmLibraryAbiVersion() == pcmAbiVersion;
      // The one sign of a target no library was bundled for.
      // ignore: avoid_catching_errors
    } on ArgumentError {
      return false;
    }
  }

  /// The clock of [PcmPlayerStats], which does not go while the device sleeps.
  static Duration get now => Duration(microseconds: pcmNow() ~/ 1000);

  static Pointer<Char> _text(String? text, Allocator allocator) =>
      text == null ? nullptr : text.toNativeUtf8(allocator: allocator).cast();

  static final NativeFinalizer _finalizer = NativeFinalizer(
    Native.addressOf(pcmPlayerDestroy),
  );

  final Pointer<PcmPlayerHandle> _handle;
  final RawReceivePort _port;
  final StreamController<PcmPlayerEvent> _events = StreamController.broadcast();
  bool _isDisposed = false;

  /// How many samples of one channel the file is long.
  final int length;

  /// The address of a `void release(void* player)` that pauses and returns once
  /// the output stands: what has to be before an audio session is turned off.
  static final int releaser =
      Native.addressOf<NativeFunction<Void Function(Pointer<PcmPlayerHandle>)>>(
        pcmPlayerRelease,
      ).address;

  /// The address of the `mpx_sound_read_fn` that takes the sound of a
  /// [PcmPlayer.pulled], by the number [openTap] gave.
  static final int reader =
      Native.addressOf<
            NativeFunction<Int32 Function(Pointer<Void>, Pointer<Float>, Int32)>
          >(pcmTapRead)
          .address;

  /// The number to call [reader] with; 0 when too many are open. It may be
  /// called for longer than this lives: it says then that there is no more.
  int openTap() => _isDisposed ? 0 : pcmTapOpen(_handle);

  /// What happens to it by itself. A broadcast stream.
  Stream<PcmPlayerEvent> get events => _events.stream;

  /// Whether it is to sound: not after the end, nor once native code has
  /// paused it.
  bool get isPlaying => !_isDisposed && pcmPlayerPlays(_handle) != 0;

  /// Whether it stands at its end: not once it was sought, although its
  /// [PcmPlayerEvent.ended] may come after that.
  bool get isAtEnd => !_isDisposed && pcmPlayerIsAtEnd(_handle) != 0;

  /// The player for native code: what [pauser] and [releaser] are called with.
  int get address => _handle.address;

  /// The address of a `void pause(void* player)` for any thread, which does
  /// not wait: what the sound arbiter's hand calls at a system event.
  static final int pauser =
      Native.addressOf<NativeFunction<Void Function(Pointer<PcmPlayerHandle>)>>(
        pcmPlayerPause,
      ).address;

  /// The sample that is heard now; after a [seek] the one asked for.
  int get position => _isDisposed ? 0 : pcmPlayerPosition(_handle);

  /// How it did so far.
  PcmPlayerStats get stats => using((arena) {
    final stats = arena<PcmStatsStruct>();
    if (!_isDisposed) pcmPlayerStats(_handle, stats);
    return PcmPlayerStats._(stats.ref);
  });

  /// Sounds from where it stands.
  void play() {
    if (_isDisposed) return;
    pcmPlayerPlay(_handle);
  }

  /// Falls silent within a moment and stands there.
  void pause() {
    if (_isDisposed) return;
    pcmPlayerPause(_handle);
  }

  /// Goes to the sample [position], held to the file, playing or not. The last
  /// of many calls counts.
  void seek(int position) {
    if (_isDisposed) return;
    pcmPlayerSeek(_handle, position);
  }

  /// Whether it waits for more of its file, as its events have told so far.
  bool get isWaiting => _isWaiting;
  bool _isWaiting = false;

  /// Has it try again where it waits for more of its file; it does not try by
  /// itself.
  void landed() {
    if (_isDisposed) return;
    pcmPlayerLanded(_handle);
  }

  /// How fast it plays, 1 for the file's own speed.
  double get speed => _speed;
  double _speed = 1;

  /// Plays at [speed] with the pitch of the file, at once and from where it
  /// is. Held to 0.25 to 4.
  void setSpeed(double speed) {
    assert(speed > 0, 'a speed is more than 0');
    if (_isDisposed) return;
    _speed = speed.clamp(.25, 4);
    pcmPlayerSpeed(_handle, _speed);
  }

  /// Goes evenly to [volume], 0 to 8, [over] a time, natively: a fade or a duck
  /// goes on while Dart is busy.
  void setVolume(double volume, {Duration over = Duration.zero}) {
    if (_isDisposed) return;
    pcmPlayerVolume(_handle, volume, SampleTime.samplesIn(over));
  }

  /// The last [frames] that went out, both channels in one, as the file has
  /// them: before the volume. Fewer right after a start or a seek, none while
  /// it does not play.
  Float32List recent(int frames) {
    if (_isDisposed) return Float32List(0);
    return using((arena) {
      final out = arena<Float>(frames);
      final count = pcmPlayerRecent(_handle, out, frames);
      return Float32List.fromList(out.asTypedList(count));
    });
  }

  /// Pauses and returns once the output stands, or after [PcmOutput.limit].
  void release() {
    if (_isDisposed) return;
    pcmPlayerRelease(_handle);
  }

  /// Goes on in the output device [id], as in [PcmOutput.device].
  // Not a field that is read: a name for an action.
  // ignore: use_setters_to_change_properties
  void setDevice(String? id) {
    if (_isDisposed) return;
    using((arena) => pcmPlayerDevice(_handle, _text(id, arena)));
  }

  /// Goes on in a new output: what has to follow a loss of the system's sound
  /// service, which leaves the old one dead without a word.
  void reopenOutput() {
    if (_isDisposed) return;
    pcmPlayerReopen(_handle);
  }

  /// Keeps the output from doing anything for [time], as a device that hangs.
  @visibleForTesting
  void stallOutput(Duration time) =>
      pcmPlayerStall(_handle, time.inMilliseconds);

  /// Takes the output away, as if its device were unplugged.
  @visibleForTesting
  void loseOutput() => pcmPlayerLose(_handle);

  /// Has a [PcmOutput.silent] fall dead without a word, as the system's do
  /// when its sound service is lost.
  @visibleForTesting
  void breakOutput() => pcmPlayerBreak(_handle);

  /// Takes the next [frames] stereo frames, as a device does.
  Float32List pull(int frames) => using((arena) {
    final out = arena<Float>(frames * 2);
    if (!_isDisposed) pcmPlayerRead(_handle.cast(), out, frames);
    return Float32List.fromList(out.asTypedList(frames * 2));
  });

  void _heard(Object? message) {
    if (_isDisposed) return;
    switch (message) {
      case PcmEventNumber.ended:
        _events.add(PcmPlayerEvent.ended);
      case PcmEventNumber.heard:
        _events.add(PcmPlayerEvent.heard);
      case PcmEventNumber.unreadable:
        _events.add(PcmPlayerEvent.unreadable);
      case PcmEventNumber.noOutput:
        _events.add(PcmPlayerEvent.noOutput);
      case PcmEventNumber.outputLost:
        _events.add(PcmPlayerEvent.outputLost);
      case PcmEventNumber.waits:
        _isWaiting = true;
        _events.add(PcmPlayerEvent.waits);
      case PcmEventNumber.goesOn:
        _isWaiting = false;
        _events.add(PcmPlayerEvent.goesOn);
    }
  }

  /// Falls silent and closes the file. Idempotent.
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    _finalizer.detach(this);
    pcmPlayerDestroy(_handle.cast());
    _port.close();
    await _events.close();
  }
}

/// What happens to a [PcmPlayer] by itself.
enum PcmPlayerEvent {
  /// It handed its last sound to its output and stands. That sound may still
  /// be on its way out.
  ended,

  /// Its last sound has left its own output, after [ended]. Not of a
  /// [PcmPlayer.pulled], nor once it was sought or played again.
  heard,

  /// The file cannot be read any further; it ends where that is.
  unreadable,

  /// There is no output, or it did not run within [PcmOutput.limit]: it stands
  /// and does not sound later by itself.
  noOutput,

  /// The device of its output is gone. It goes on in the system's default
  /// one.
  outputLost,

  /// Nothing is left to hear until more of its file is there and it is told so
  /// ([PcmPlayer.landed]). It goes on by itself then.
  waits,

  /// It no longer waits.
  goesOn,
}

/// The output of a [PcmPlayer]: the system's audio unit.
///
/// It takes no audio session and no focus; those are the sound arbiter's. On
/// macOS it follows the system's default device, unless told to use a
/// [device].
@immutable
final class PcmOutput {
  /// Creates the setup of an output.
  const PcmOutput({
    this.device,
    this.isMuted = false,
    this.limit = const Duration(seconds: 3),
    this.closesAfter = const Duration(milliseconds: 500),
  }) : latency = Duration.zero,
       _kind = PcmOutputNumber.system;

  /// An output that takes the time of a real one and is heard by nobody. A
  /// sound is [latency] on its way out of it, as of a wireless device.
  @visibleForTesting
  const PcmOutput.silent({
    this.limit = const Duration(seconds: 3),
    this.closesAfter = const Duration(milliseconds: 500),
    this.latency = Duration.zero,
  }) : device = null,
       isMuted = true,
       _kind = PcmOutputNumber.silent;

  final int _kind;

  /// The device of a Mac, by the system's own id for it or by the one of
  /// `mpx_core`'s sound device layer. Null for the system's
  /// default one, which also replaces one that is not there.
  final String? device;

  /// Whether silence goes out, with everything else as if it were heard: for
  /// measuring.
  final bool isMuted;

  /// How long a player that is to sound waits for its output to run before it
  /// gives up. A device may never open.
  final Duration limit;

  /// How long the output runs on after the sound, so that the next one begins
  /// at once.
  final Duration closesAfter;

  /// How long a sound of a [PcmOutput.silent] is on its way out.
  final Duration latency;
}

/// How a [PcmPlayer] did.
@immutable
final class PcmPlayerStats {
  PcmPlayerStats._(PcmStatsStruct stats)
    : underruns = stats.underruns,
      soundAt = _time(stats.soundAt),
      silentAt = _time(stats.silentAt),
      outputFrames = stats.outputFrames,
      outputAt = _time(stats.outputAt),
      taking = Duration(microseconds: stats.taking ~/ 1000),
      making = Duration(microseconds: stats.making ~/ 1000),
      readyIn = Duration(microseconds: stats.readyIn ~/ 1000),
      isOutputRunning = stats.isOutputRunning != 0;

  static Duration? _time(int nanoseconds) =>
      nanoseconds == 0 ? null : Duration(microseconds: nanoseconds ~/ 1000);

  /// How often its output wanted more than was ready.
  final int underruns;

  /// When the first sample after the last play or seek left the device, by
  /// [PcmPlayer.now]. Null until then.
  final Duration? soundAt;

  /// When the last sample left the device.
  final Duration? silentAt;

  /// The frames the output has taken, silent ones too.
  final int outputFrames;

  /// When the last of [outputFrames] leaves: with it, the output's clock.
  final Duration? outputAt;

  /// How long the output's thread was busy with the player.
  final Duration taking;

  /// The processor's time of the player's own thread.
  final Duration making;

  /// How long the last seek or change of speed took to be ready.
  final Duration readyIn;

  /// Whether the output runs.
  final bool isOutputRunning;
}
