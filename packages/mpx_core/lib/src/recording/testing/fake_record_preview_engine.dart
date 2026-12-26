import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/recording/record_picture.dart';
import 'package:mpx_core/src/recording/record_preview_engine.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';

/// A [RecordPreviewEngine] that plays nothing: a test lets time pass.
final class FakeRecordPreviewEngine implements RecordPreviewEngine {
  /// Creates an engine. Takes at the paths [unplayable] fail, and a round
  /// video has [picture] once it is open.
  FakeRecordPreviewEngine({this.unplayable = const {}, this.picture});

  /// The files it cannot play.
  final Set<String> unplayable;

  /// The picture every round video has.
  final RecordPicture? picture;

  /// Every track opened, oldest first.
  final List<FakeRecordPreviewTrack> opened = [];

  /// The latest track.
  FakeRecordPreviewTrack get last => opened.last;

  @override
  FakeRecordPreviewTrack open(RecordedTake take) {
    final track = FakeRecordPreviewTrack._(take);
    opened.add(track);
    scheduleMicrotask(() {
      if (unplayable.contains(take.path)) return track.fail();
      if (take.kind == RecordKind.round) track.show(picture);
    });
    return track;
  }

  /// Lets [time] pass for every track that plays.
  void pass(Duration time) {
    for (final track in [...opened]) {
      track.pass(time);
    }
  }
}

/// A track of [FakeRecordPreviewEngine].
final class FakeRecordPreviewTrack implements RecordPreviewTrack {
  FakeRecordPreviewTrack._(this.take);

  /// What it plays.
  final RecordedTake take;

  final ValueNotifier<RecordPreviewState> _state = ValueNotifier(
    const RecordPreviewState(),
  );

  /// Whether it plays.
  bool isPlaying = false;

  /// Whether [close] was called.
  bool isClosed = false;

  /// What a [close] waits for.
  Future<void> closesAfter = Future<void>.value();

  /// Every volume it was given with the way to it, oldest first.
  final List<(double, Duration)> volumes = [];

  @override
  ValueListenable<RecordPreviewState> get state => _state;

  void _tell({
    RecordPreviewStand? stand,
    Duration? position,
    RecordPicture? picture,
  }) {
    if (isClosed) return;
    _state.value = RecordPreviewState(
      stand: stand ?? _state.value.stand,
      position: position ?? _state.value.position,
      picture: picture ?? _state.value.picture,
    );
  }

  /// Lets [time] pass.
  void pass(Duration time) {
    if (!isPlaying || _state.value.stand != RecordPreviewStand.open) return;
    final position = _state.value.position + time;
    position < take.duration
        ? _tell(position: position)
        : _tell(position: take.duration, stand: RecordPreviewStand.ended);
  }

  /// Gives it [picture].
  void show(RecordPicture? picture) => _tell(picture: picture);

  /// Says that the file cannot be played.
  void fail() => _tell(stand: RecordPreviewStand.failed);

  @override
  void play() => isPlaying = !isClosed;

  @override
  void pause() => isPlaying = false;

  @override
  void seek(Duration position) => _tell(
    position: position,
    stand: _state.value.stand == RecordPreviewStand.failed
        ? null
        : RecordPreviewStand.open,
  );

  @override
  void setVolume(double volume, {Duration fade = Duration.zero}) {
    if (!isClosed) volumes.add((volume, fade));
  }

  @override
  Future<void> close() {
    isClosed = true;
    isPlaying = false;
    return closesAfter;
  }
}
