import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/recording/record_picture.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';

/// Plays the take of a preview: the engine under a record session. The session
/// decides when it sounds, what part of the take, and asks the sound arbiter;
/// an engine only plays.
///
/// ## Contract
///
/// - [open] gives a track at once, paused at the start. What is asked of it
///   before the file is open is done once it is. Nothing is thrown: a file
///   that cannot be played is [RecordPreviewStand.failed].
/// - A seek is in the state at once. While it plays the position is told often
///   enough to end it by, every 50 ms or oftener.
/// - A round video has its picture from the first frame on, playing or not.
/// - It files no claim and touches nothing of the platform's sound state, and
///   it is no player of a queue.
/// - After [RecordPreviewTrack.close], which is idempotent, nothing is told. It
///   completes, always, once the file and the device are free.
///
/// `RecordPreviewEngineContract` (in `testing.dart`) holds every implementation
/// to this.
abstract interface class RecordPreviewEngine {
  /// Opens the whole file of [take]; its trim is the session's.
  RecordPreviewTrack open(RecordedTake take);
}

/// One take opened by a [RecordPreviewEngine].
abstract interface class RecordPreviewTrack {
  /// Where it stands.
  ValueListenable<RecordPreviewState> get state;

  /// Plays from where it is.
  void play();

  /// Stands still.
  void pause();

  /// Goes to [position] in the file.
  void seek(Duration position);

  /// Goes to [volume], 0 to 1, over [fade]. It starts at 1.
  void setVolume(double volume, {Duration fade = Duration.zero});

  /// Gives everything back.
  Future<void> close();
}

/// Whether a [RecordPreviewTrack] can play.
enum RecordPreviewStand {
  /// It plays, or would when asked.
  open,

  /// It played to the end of the file; a seek leaves it.
  ended,

  /// The file cannot be played.
  failed,
}

/// See [RecordPreviewTrack.state].
@immutable
final class RecordPreviewState {
  /// Creates a state; without arguments that of a track just opened.
  const RecordPreviewState({
    this.stand = RecordPreviewStand.open,
    this.position = Duration.zero,
    this.picture,
  });

  /// Whether it can play.
  final RecordPreviewStand stand;

  /// Where it is in the file.
  final Duration position;

  /// The picture of a round video, once there is a frame.
  final RecordPicture? picture;

  @override
  bool operator ==(Object other) =>
      other is RecordPreviewState &&
      other.stand == stand &&
      other.position == position &&
      other.picture == picture;

  @override
  int get hashCode => Object.hash(stand, position, picture);

  @override
  String toString() => 'RecordPreviewState(${stand.name}, $position, $picture)';
}
