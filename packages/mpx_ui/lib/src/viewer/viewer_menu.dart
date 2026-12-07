import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/menu/presented_menu.dart';
import 'package:mpx_ui/src/viewer/gallery_source.dart';
import 'package:mpx_ui/src/viewer/viewer_actions.dart';
import 'package:mpx_ui/src/viewer/viewer_policy.dart';
import 'package:mpx_ui/src/viewer/viewer_video.dart';

/// Presents one of the viewer's menus in the host's own look
/// ([ViewerChrome.presentMenu]) and answers the menu it put up.
typedef ViewerMenuPresenter =
    PresentedMenu Function(BuildContext context, ViewerMenu menu);

/// A menu of the viewer's top bar that a host presents: the overflow menu
/// ([ViewerMoreMenu]) or the video settings ([ViewerSettingsMenu]).
///
/// The viewer keeps its controls shown while the menu is up and closes the
/// menu when they hide, when the item changes and when the viewer closes.
@immutable
sealed class ViewerMenu {
  const ViewerMenu._({
    required this.anchor,
    required this.held,
    required this.index,
    required this.item,
  });

  /// The button that opened the menu, in global coordinates.
  final Rect anchor;

  /// Whether a press still down opened it (dragged down out of the button):
  /// the press then drives the menu through [PresentedMenu.track] and
  /// [PresentedMenu.release].
  final bool held;

  /// The index of the item shown.
  final int index;

  /// The item shown.
  final GalleryItem item;
}

/// The overflow menu: the item's [actions] that are not in the bar, in
/// order, followed live through [liveActions]. A row runs its action through [onSelected], which hands it the
/// item and its file as a tap in the package's own menu does.
final class ViewerMoreMenu extends ViewerMenu {
  /// The overflow menu; the viewer makes them.
  const ViewerMoreMenu({
    required super.anchor,
    required super.held,
    required super.index,
    required super.item,
    required this.actions,
    required this.liveActions,
    required this.onSelected,
  }) : super._();

  /// The menu's actions as it opens.
  final List<ViewerAction> actions;

  /// The menu's actions as they are now, starting at [actions]: they change
  /// while the menu is up when the host's do (a right taken away), and the
  /// host's menu redraws its rows from them. When none is left the list
  /// turns empty and the viewer closes the menu.
  final ValueListenable<List<ViewerAction>> liveActions;

  /// Runs [action] on the item.
  final ValueChanged<ViewerAction> onSelected;
}

/// The video settings: the speed, the qualities when there is a choice, and
/// the loop.
final class ViewerSettingsMenu extends ViewerMenu {
  /// The settings; the viewer makes them.
  const ViewerSettingsMenu({
    required super.anchor,
    required super.held,
    required super.index,
    required super.item,
    required this.settings,
    required this.strings,
  }) : super._();

  /// What the settings show and set.
  final ViewerVideoSettings settings;

  /// The video controls' texts ("Speed", "Quality"), for a host that has
  /// none of its own.
  final ViewerVideoStrings strings;
}

/// What the video settings of the item playing show and set.
@immutable
final class ViewerVideoSettings {
  /// Settings over a player.
  const ViewerVideoSettings({
    required this.speed,
    required this.speedRule,
    required this.onSpeed,
    this.qualities = const [],
    this.quality,
    this.onQuality,
    this.looping,
    this.onLooping,
  });

  /// The speed playing; it changes as a speed is set, while the menu is up.
  final ValueListenable<double> speed;

  /// The policy's speeds: the range, the presets the settings list, the
  /// rounding a slider settles to ([ViewerSpeedRule.settle]).
  final ViewerSpeedRule speedRule;

  /// Plays at a speed, kept as the policy's speed memory says.
  final ValueChanged<double> onSpeed;

  /// The qualities offered; a choice only when there are two or more.
  final List<ViewerQuality> qualities;

  /// The quality playing.
  final ViewerQuality? quality;

  /// Moves to a quality at the same position and play state.
  final ValueChanged<ViewerQuality>? onQuality;

  /// Whether the video loops; it changes as the loop is set, while the menu
  /// is up. No loop row when null.
  final ValueListenable<bool>? looping;

  /// Loops the video, or stops looping it, whatever the policy's loop rule
  /// says, for as long as the item plays.
  final ValueChanged<bool>? onLooping;
}
