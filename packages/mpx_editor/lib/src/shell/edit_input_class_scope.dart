import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';

/// Keeps the input class of [child] at what the user last pointed with, so a
/// laptop with a touch screen changes class as its user does.
///
/// It hears every pointer event of the app, not only those over [child]: the
/// class is the user's, not the place's.
class EditInputClassScope extends StatefulWidget {
  /// Follows the pointer for [child].
  const EditInputClassScope({required this.child, super.key});

  /// The subtree that reads the class.
  final Widget child;

  /// The class at [context]: the closest scope's live one, or the class the
  /// theme's platform starts at without a scope.
  static EditInputClass of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_EditInputClassMark>()
          ?.input ??
      EditInputClass.forPlatform(Theme.of(context).platform);

  @override
  State<EditInputClassScope> createState() => _EditInputClassScopeState();
}

class _EditInputClassScopeState extends State<EditInputClassScope> {
  // Null until the first event: the class of a scope around this one, or the
  // platform's, which may change with the theme.
  EditInputClass? _seen;

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    super.dispose();
  }

  void _onPointer(PointerEvent event) {
    // These announce a device, not its use.
    if (event is PointerAddedEvent || event is PointerRemovedEvent) return;
    final next = EditInputClass.fromKind(event.kind);
    if (next == null || next == _seen) return;
    setState(() => _seen = next);
  }

  @override
  Widget build(BuildContext context) => _EditInputClassMark(
    input: _seen ?? EditInputClassScope.of(context),
    child: widget.child,
  );
}

class _EditInputClassMark extends InheritedWidget {
  const _EditInputClassMark({required this.input, required super.child});

  final EditInputClass input;

  @override
  bool updateShouldNotify(_EditInputClassMark oldWidget) =>
      input != oldWidget.input;
}
