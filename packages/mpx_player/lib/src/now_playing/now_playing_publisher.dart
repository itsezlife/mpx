import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/now_playing/now_playing_command.dart';
import 'package:mpx_player/src/now_playing/now_playing_details.dart';
import 'package:mpx_player/src/now_playing/now_playing_policy.dart';
import 'package:mpx_player/src/now_playing/now_playing_state.dart';
import 'package:mpx_player/src/now_playing/now_playing_surface.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_slot_state.dart';
import 'package:mpx_player/src/shared/playback_volume.dart';
import 'package:mpx_player/src/shared/shared_player.dart';

/// Shows what a [SharedPlayer] plays in the system's media controls, and brings
/// their commands back to it.
final class NowPlayingPublisher {
  /// Creates the app's publisher.
  NowPlayingPublisher({
    required SharedPlayer player,
    required NowPlayingSurface surface,
    required NowPlayingLookup detailsOf,
    this.policy = const NowPlayingPolicy(),
    void Function(PlaybackItem item)? onOpen,
    Duration Function()? clock,
  }) : _player = player,
       _surface = surface,
       _detailsOf = detailsOf,
       _onOpen = onOpen,
       _clock = clock ?? _elapsedOf(Stopwatch()..start()) {
    _changes.addListener(_changed);
  }

  // How far the player's clock and the system's may drift apart unsaid.
  static const Duration _slack = Duration(seconds: 1);

  static Duration Function() _elapsedOf(Stopwatch watch) =>
      () => watch.elapsed;

  /// Its choices.
  final NowPlayingPolicy policy;

  final SharedPlayer _player;
  final NowPlayingSurface _surface;
  final NowPlayingLookup _detailsOf;
  final void Function(PlaybackItem item)? _onOpen;
  final Duration Function() _clock;
  late final Listenable _changes = Listenable.merge([
    _player.voice.state,
    _player.music.state,
    _player.volume,
  ]);

  NowPlayingState _shown = const NowPlayingState.hidden();
  Duration _shownAt = Duration.zero;
  PlaybackItem? _followed;
  ValueListenable<NowPlayingDetails>? _details;
  bool _isPending = false;

  /// Says whether the app is locked.
  void setLocked({required bool locked}) {}

  /// Takes the entry away for good.
  void dispose() {}

  // One start moves both slots several times: they are read once it is over.
  void _changed() {
    if (_isPending) return;
    _isPending = true;
    scheduleMicrotask(_tell);
  }

  void _tell() {
    _isPending = false;
    final next = _read();
    final now = _clock();
    if (!_isNews(next, now)) return;
    _shown = next;
    _shownAt = now;
    _surface.show(next);
  }

  // The surface counts the position on by itself: only a jump is news.
  bool _isNews(NowPlayingState next, Duration now) {
    final shown = _shown;
    if (shown is! NowPlayingState$Shown ||
        next is! NowPlayingState$Shown ||
        !next.isSameBut(shown)) {
      return next != shown;
    }
    final expected = shown.position + (now - _shownAt) * shown.rate;
    final gap = (next.position - expected).abs();
    return gap > (shown.rate == 0 ? Duration.zero : _slack);
  }

  NowPlayingState _read() {
    final slot = _player.foremost.value;
    final state = slot?.state.value;
    final controls = policy.controls[state?.item?.kind];
    final details = _follow(controls == null ? null : state?.item);
    if (slot == null ||
        state is! PlaybackSlotState$Holding ||
        controls == null ||
        details == null) {
      return const NowPlayingState.hidden();
    }
    final volume = _player.volume.value;
    final offered = {
      for (final control in controls)
        if (_offers(control, state)) control,
    };
    return NowPlayingState$Shown(
      item: state.item,
      details: details.value,
      status: switch (state) {
        PlaybackSlotState$Playing() => NowPlayingStatus.playing,
        PlaybackSlotState$Loading() => NowPlayingStatus.loading,
        PlaybackSlotState$Paused() ||
        PlaybackSlotState$Failed() => NowPlayingStatus.paused,
      },
      controls: offered,
      position: slot.position,
      duration: state.duration,
      speed: state.speed,
      repeat: state.repeat,
      volume: switch (volume) {
        _ when !offered.contains(NowPlayingControl.volume) => null,
        PlaybackVolume(isMuted: true) => 0,
        PlaybackVolume(:final level) => level,
      },
    );
  }

  /// Listens to the details of [item] and of no other.
  ValueListenable<NowPlayingDetails>? _follow(PlaybackItem? item) {
    if (item == _followed) return _details;
    _details?.removeListener(_changed);
    _followed = item;
    return _details = item == null
        ? null
        : (_detailsOf(item)..addListener(_changed));
  }

  bool _offers(NowPlayingControl control, PlaybackSlotState$Holding state) =>
      _surface.controls.contains(control) &&
      switch (control) {
        NowPlayingControl.next => state.hasNext || !policy.stepsNeedNeighbour,
        NowPlayingControl.previous =>
          state.hasPrevious || !policy.stepsNeedNeighbour,
        NowPlayingControl.open => _onOpen != null,
        _ => true,
      };
}
