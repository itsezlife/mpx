import 'package:mpx_player/src/now_playing/now_playing_command.dart';
import 'package:mpx_player/src/now_playing/now_playing_state.dart';

/// Takes a command from outside. False when it was not on offer, and nothing
/// was done.
typedef NowPlayingCommandHandler = bool Function(NowPlayingCommand command);

/// The system's media controls of one platform: where a
/// `NowPlayingPublisher` shows what plays and where its commands come from.
///
/// - It shows the last [show]n state, nothing before the first. The same state
///   again tells its position anew: the item went back to it.
/// - It offers the controls of that state and no other, and tells a command of
///   those only, as it came: the player moves, and a new state follows. It never
///   moves a player itself.
/// - The position is told when it jumps. Between two states it goes on from
///   there by `NowPlayingState$Shown.rate`, which is the surface's to count
///   where its system does not.
/// - What the state's `wakes` names is kept awake until a state does not name
///   it, also while nothing is shown.
/// - It does not touch the app's sound: the session, the focus and the route
///   are the sound arbiter's.
/// - After [dispose] it shows nothing, keeps nothing awake and tells nothing.
///   Disposing again is harmless.
///
/// `NowPlayingSurfaceContract` (in `testing.dart`) holds every implementation
/// to this.
abstract interface class NowPlayingSurface {
  /// What the system can offer at all. It does not change.
  Set<NowPlayingControl> get controls;

  /// Sends the commands to [onCommand] from now on. Called once, before the
  /// first [show].
  void attach(NowPlayingCommandHandler onCommand);

  /// Shows [state].
  void show(NowPlayingState state);

  /// Takes everything back.
  void dispose();
}
