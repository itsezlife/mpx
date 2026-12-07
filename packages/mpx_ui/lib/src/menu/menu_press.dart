import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/menu/presented_menu.dart';

/// A control whose menu also opens by a press dragged down out of it: once
/// the finger crosses the control's bottom edge, [open] is called with the
/// control's rectangle and the press goes on to drive the menu it returns
/// ([PresentedMenu.track] as it moves, [PresentedMenu.release] as it lifts),
/// so a finger slid onto a row and lifted chooses it.
///
/// The press is followed with a raw pointer listener, not a gesture
/// recognizer: the control's own tap must keep winning a plain tap, and a
/// recognizer for the drag would enter the arena against it. A press that
/// leaves the control moves past the tap slop, so the tap is rejected by
/// then and only the menu acts on the lift.
class MenuPress extends StatefulWidget {
  /// A control around [child]; [open] returns the menu it opened, or null
  /// when none opened (one is up already).
  const MenuPress({required this.open, required this.child, super.key});

  /// Opens the menu at the control's rectangle (global) for a press.
  final PresentedMenu? Function(Rect anchor) open;

  /// The control.
  final Widget child;

  @override
  State<MenuPress> createState() => _MenuPressState();
}

class _MenuPressState extends State<MenuPress> {
  int? _pointer;
  PresentedMenu? _menu;

  void _down(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _menu = null;
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    if (_menu case final menu?) {
      menu.track(event.position);
      return;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    if (event.localPosition.dy <= box.size.height) return;
    final menu = _menu = widget.open(box.localToGlobal(Offset.zero) & box.size);
    menu?.track(event.position);
  }

  void _up(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    _menu?.release();
    _end();
  }

  void _cancel(PointerCancelEvent event) {
    if (event.pointer != _pointer) return;
    _menu?.cancel();
    _end();
  }

  void _end() {
    _pointer = null;
    _menu = null;
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _down,
    onPointerMove: _move,
    onPointerUp: _up,
    onPointerCancel: _cancel,
    child: widget.child,
  );
}
