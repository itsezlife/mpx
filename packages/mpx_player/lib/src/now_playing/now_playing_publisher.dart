import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/now_playing/now_playing_command.dart';
import 'package:mpx_player/src/now_playing/now_playing_details.dart';
import 'package:mpx_player/src/now_playing/now_playing_policy.dart';
import 'package:mpx_player/src/now_playing/now_playing_state.dart';
import 'package:mpx_player/src/now_playing/now_playing_surface.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';
import 'package:mpx_player/src/shared/playback_slot_state.dart';
import 'package:mpx_player/src/shared/playback_volume.dart';
import 'package:mpx_player/src/shared/shared_player.dart';
import 'package:mpx_player/src/shared/shared_player_policy.dart';

/// Shows what a [SharedPlayer] plays in the system's media controls, and brings
/// their commands back to it.
///
/// It shows [SharedPlayer.foremost], the slot a bar shows, and every command
/// acts on that slot as a view's would. The surface is told once per change and
/// nothing while an item merely plays on; the position only when it jumps.
///
/// A host creates one per app, beside its shared player, and disposes it before
/// the player. What is its own to choose: the texts and the cover (the lookup),
/// the kinds and controls ([policy]), what opening does, and the whole
/// [NowPlayingSurface].
final class NowPlayingPublisher {
  /// Creates the app's publisher.
  ///
  /// It shows on [surface], and owns it. [detailsOf] says what an item is
  /// called; [policy] is the platform's preset when null. [onOpen] is asked to
  /// show an item in the app; without it that is not offered. [clock] tells the
  /// time since any moment, for tests.
  NowPlayingPublisher({
    required SharedPlayer player,
    required NowPlayingSurface surface,
    required NowPlayingLookup detailsOf,
    NowPlayingPolicy? policy,
    void Function(PlaybackItem item)? onOpen,
    Duration Function()? clock,
  }) : _player = player,
       _surface = surface,
       _detailsOf = detailsOf,
       policy = policy ?? NowPlayingPolicy.of(defaultTargetPlatform),
       _onOpen = onOpen,
       _clock = clock ?? _elapsedOf(Stopwatch()..start()) {
    _surface.attach(_obey);
    _changes.addListener(_changed);
    _changed();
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

  // The last order of each slot that is not a shuffle.
  final Map<PlaybackSlotKind, PlaybackOrder> _orders = {};
  bool _isLocked = false;
  bool _isDisposed = false;
  bool _isPending = false;

  // Whether the user moved the item in the system's controls, which wait to
  // hear where it is.
  bool _wasMoved = false;

  /// Says whether the app is locked; see [NowPlayingPolicy.hidesWhenLocked].
  /// `SharedPlayer.lock` is told besides.
  void setLocked({required bool locked}) {
    _isLocked = locked;
    _changed();
  }

  /// Takes the entry away for good.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _changes.removeListener(_changed);
    _follow(null);
    _surface.dispose();
  }

  // One start moves both slots several times: they are read once it is over.
  void _changed() {
    if (_isPending || _isDisposed) return;
    _isPending = true;
    scheduleMicrotask(_tell);
  }

  void _tell() {
    _isPending = false;
    if (_isDisposed) return;
    final next = _read();
    final now = _clock();
    final isNews = _isNews(next, now);
    _wasMoved = false;
    if (!isNews) return;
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
    return gap > (shown.rate == 0 || _wasMoved ? Duration.zero : _slack);
  }

  NowPlayingState _read() {
    final slot = _player.foremost.value;
    final state = slot?.state.value;
    final controls = _isLocked && policy.hidesWhenLocked
        ? null
        : policy.controls[state?.item?.kind];
    final details = _follow(controls == null ? null : state?.item);
    if (slot == null ||
        state is! PlaybackSlotState$Holding ||
        controls == null ||
        details == null) {
      return NowPlayingState.hidden(wakes: _wakes);
    }
    if (state.order != PlaybackOrder.shuffled) _orders[slot.kind] = state.order;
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
      speeds: _player.policy.speeds.offered,
      skipBy: policy.skipBy,
      repeat: state.repeat,
      isShuffled: state.order == PlaybackOrder.shuffled,
      volume: switch (volume) {
        _ when !offered.contains(NowPlayingControl.volume) => null,
        PlaybackVolume(isMuted: true) => 0,
        PlaybackVolume(:final level) => level,
      },
      wakes: _wakes,
    );
  }

  // Of both slots: music may play on under a voice that stands.
  Set<NowPlayingWake> get _wakes {
    final states = [_player.voice.state.value, _player.music.state.value];
    bool has(Set<SoundKind> kinds, bool Function(PlaybackSlotState) holds) =>
        states.any((state) => kinds.contains(state.item?.kind) && holds(state));
    return {
      // An app asleep could not play on after a call.
      if (has(policy.keepsAppAwake, (state) => state.isOn || _comesBack(state)))
        NowPlayingWake.app,
      if (has(policy.keepsScreenOn, (state) => state.isOn))
        NowPlayingWake.screen,
    };
  }

  static bool _comesBack(PlaybackSlotState state) =>
      state is PlaybackSlotState$Paused && state.comesBack;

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
        NowPlayingControl.speed => _player.policy.speeds.appliesTo(
          PlaybackSlotKind.of(state.item.kind),
          state.duration,
        ),
        NowPlayingControl.open => _onOpen != null,
        // Without a length there is no place to ask for.
        NowPlayingControl.seek =>
          (state.duration ?? Duration.zero) > Duration.zero,
        _ => true,
      };

  // --- Commands ---

  // Read anew: the player may have moved on since the entry was shown.
  bool _obey(NowPlayingCommand command) {
    final slot = _player.foremost.value;
    final state = _read();
    if (slot == null ||
        state is! NowPlayingState$Shown ||
        !state.controls.contains(command.control)) {
      return false;
    }
    switch (command) {
      case NowPlayingCommand$Play():
        slot.play();
      case NowPlayingCommand$Pause():
        slot.pause();
      case NowPlayingCommand$Toggle():
        slot.state.value.isOn ? slot.pause() : slot.play();
      case NowPlayingCommand$Stop():
        slot.close();
      case NowPlayingCommand$Previous():
        slot.previous();
      case NowPlayingCommand$Next():
        slot.next();
      case NowPlayingCommand$SeekTo(:final position):
        _seek(slot, position, state.duration);
      case NowPlayingCommand$Skip(:final amount):
        _seek(slot, state.position + amount, state.duration);
      case NowPlayingCommand$SetRepeat(:final repeat):
        slot.setRepeat(repeat);
      case NowPlayingCommand$SetShuffled(:final shuffled):
        slot.setOrder(
          shuffled
              ? PlaybackOrder.shuffled
              : _orders[slot.kind] ?? PlaybackOrder.normal,
        );
      case NowPlayingCommand$SetSpeed(:final speed):
        slot.setSpeed(speed);
      case NowPlayingCommand$SetVolume(:final level):
        _player.setVolume(level);
      case NowPlayingCommand$Open():
        _onOpen?.call(state.item);
    }
    return true;
  }

  void _seek(PlaybackSlot slot, Duration position, Duration? duration) {
    slot.seekTo(switch (position) {
      Duration(isNegative: true) => Duration.zero,
      _ when duration != null && position > duration => duration,
      _ => position,
    });
    _wasMoved = true;
    _changed();
  }
}
