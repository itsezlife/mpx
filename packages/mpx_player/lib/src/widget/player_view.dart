import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';
import 'package:mpx_player/src/player/player_state.dart';
import 'package:mpx_player/src/player/player_trace.dart';
import 'package:mpx_player/src/pool/player_pool.dart';
import 'package:mpx_player/src/widget/player_texture_vm.dart'
    if (dart.library.js_interop) 'package:mpx_player/src/widget/player_texture_js.dart'
    as environment_specific;

/// Shows the picture of a leased player: its texture, turned upright and
/// fitted into the space it is given.
///
/// Until the player has rendered its first frame the view shows [standIn]
/// (the frame a bubble showed, a thumbnail), so a hand-off from another
/// surface never flashes empty. While it is mounted it counts as a view of the
/// player (`PlayerLease.attachView`), which the pool's budget releases last.
///
/// The view does not own the lease: the surface that took it releases it.
class PlayerView extends StatefulWidget {
  /// Creates a view of [lease].
  const PlayerView({
    required this.lease,
    super.key,
    this.fit = BoxFit.contain,
    this.standIn,
  });

  /// The player to show.
  final PlayerLease lease;

  /// How the picture fills the view.
  final BoxFit fit;

  /// What shows until the first frame; nothing when null.
  final Widget? standIn;

  @override
  State<PlayerView> createState() => _PlayerViewState();
}

class _PlayerViewState extends State<PlayerView> {
  late PlayerViewAttachment _attachment;
  // Whether this view built the texture yet: its first build is marked in
  // the timeline (the frame it goes into reaches the screen after it).
  bool _textureMarked = false;

  @override
  void initState() {
    super.initState();
    _attachment = widget.lease.attachView();
  }

  @override
  void didUpdateWidget(PlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.lease, widget.lease)) {
      _attachment.detach();
      _attachment = widget.lease.attachView();
      _textureMarked = false;
    }
  }

  @override
  void dispose() {
    _attachment.detach();
    super.dispose();
  }

  void _markTexture(int textureId) {
    if (_textureMarked) return;
    _textureMarked = true;
    PlayerTrace.mark(
      'texture',
      PlayerTrace.keyId(widget.lease.key),
      'id=$textureId',
    );
  }

  @override
  Widget build(BuildContext context) => PlayerPicture._(
    state: widget.lease.state,
    fit: widget.fit,
    standIn: widget.standIn,
    onTexture: _markTexture,
  );
}

/// The picture a [state] tells of: its texture, turned upright and fitted into
/// the space it is given. It holds no player; a slot of a `SharedPlayer` gives
/// the state of its round video (`PlaybackSlot.picture`).
class PlayerPicture extends StatelessWidget {
  /// Creates the picture of [state].
  const PlayerPicture({
    required this.state,
    super.key,
    this.fit = BoxFit.contain,
    this.standIn,
  }) : _onTexture = null;

  const PlayerPicture._({
    required this.state,
    required this.fit,
    required this.standIn,
    required void Function(int textureId) onTexture,
  }) : _onTexture = onTexture;

  /// What the player shows; null while there is nothing.
  final ValueListenable<PlayerState?> state;

  /// How the picture fills the space.
  final BoxFit fit;

  /// What shows until the first frame; nothing when null.
  final Widget? standIn;

  final void Function(int textureId)? _onTexture;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<PlayerState?>(
    valueListenable: state,
    builder: (context, state, _) {
      final textureId = state?.textureId;
      final size = state?.videoSize;
      if (state == null ||
          textureId == null ||
          size == null ||
          !state.firstFrameRendered) {
        return standIn ?? const SizedBox.shrink();
      }
      _onTexture?.call(textureId);
      Widget picture = SizedBox.fromSize(
        size: size,
        child: environment_specific.$playerTexture(textureId),
      );
      if (state.quarterTurns % 4 != 0) {
        picture = RotatedBox(quarterTurns: state.quarterTurns, child: picture);
      }
      return ClipRect(
        child: FittedBox(fit: fit, child: picture),
      );
    },
  );
}
