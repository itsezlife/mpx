import 'package:mpx_player/src/now_playing/now_playing_command.dart';
import 'package:mpx_player/src/now_playing/now_playing_state.dart';
import 'package:mpx_player/src/now_playing/now_playing_surface.dart';
import 'package:mpx_player/src/testing/now_playing_surface_contract.dart';

/// A [NowPlayingSurface] without a system: it keeps what it is shown, and a
/// test presses its buttons.
final class FakeNowPlayingSurface implements NowPlayingSurface {
  /// Creates a surface whose system can offer [controls].
  FakeNowPlayingSurface({Set<NowPlayingControl>? controls})
    : controls = controls ?? NowPlayingControl.values.toSet();

  @override
  final Set<NowPlayingControl> controls;

  /// Every state it was shown, oldest first.
  final List<NowPlayingState> shown = [];

  /// What it shows now.
  NowPlayingState get state => _isDisposed || shown.isEmpty
      ? const NowPlayingState.hidden()
      : shown.last;

  /// Whether [dispose] ran.
  bool get isDisposed => _isDisposed;

  /// What its system's side reads.
  NowPlayingReading? get reading => switch (state) {
    NowPlayingState$Hidden() => null,
    final NowPlayingState$Shown state => NowPlayingReading(
      title: state.details.title,
      performer: state.details.performer,
      controls: state.controls,
      isPlaying: state.status == NowPlayingStatus.playing,
      position: state.position,
      duration: state.duration,
      rate: state.rate,
    ),
  };

  /// Presses the button of [command], if there is one. What the publisher
  /// answered.
  bool press(NowPlayingCommand command) => switch (state) {
    NowPlayingState$Shown(:final controls)
        when controls.contains(command.control) =>
      send(command),
    _ => false,
  };

  /// Sends [command] whether it is offered or not, as one does that was on its
  /// way while the state changed. What the publisher answered.
  bool send(NowPlayingCommand command) =>
      !_isDisposed && (_onCommand?.call(command) ?? false);

  NowPlayingCommandHandler? _onCommand;
  bool _isDisposed = false;

  @override
  void attach(NowPlayingCommandHandler onCommand) => _onCommand = onCommand;

  @override
  void show(NowPlayingState state) {
    if (!_isDisposed) shown.add(state);
  }

  @override
  void dispose() => _isDisposed = true;
}
