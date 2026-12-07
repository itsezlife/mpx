import 'package:flutter/widgets.dart';

/// A menu a host presents in place of one the package would draw (the
/// viewer's overflow menu and video settings, the library's album list),
/// as long as it is up.
///
/// The package keeps the control that opens it and the rules around it: one
/// menu at a time (a burst of taps opens one), its own state held while the
/// menu is up, and the menu closed when the control goes (the viewer's
/// controls hide, the item changes, the screen closes). The host draws the
/// menu and decides what a row does.
///
/// A press that opens a menu by sliding out of its control (a press dragged
/// down out of the button) goes on driving it: [track] as the finger moves,
/// [release] as it lifts, [cancel] if the press is cancelled. A host whose
/// menu has no slide ignores them.
abstract interface class PresentedMenu {
  /// Completes once the menu has gone.
  Future<void> get closed;

  /// Closes the menu, if it is up.
  void close();

  /// The press that opened the menu moved to [global].
  void track(Offset global);

  /// The press that opened the menu lifted.
  void release();

  /// The press that opened the menu was cancelled.
  void cancel();
}
