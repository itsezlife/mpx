import 'package:flutter/material.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';

/// What lies over the picture while there is nothing to edit: the item opens,
/// it could not be opened, or the edit is being finished. Only the last one
/// takes the bars away from the user.
class EditorCover extends StatelessWidget {
  /// The cover of [surface].
  const EditorCover({required this.surface, required this.look, super.key});

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels) = look;
    final spinner = SizedBox.square(
      dimension: 36,
      child: CircularProgressIndicator(color: tokens.foreground),
    );
    return switch (surface.session.value) {
      EditSessionState$Loading() => IgnorePointer(
        child: Center(child: spinner),
      ),
      EditSessionState$Failed(:final error) => IgnorePointer(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              labels.notOpenedFor(error),
              textAlign: TextAlign.center,
              style: DefaultTextStyle.of(
                context,
              ).style.copyWith(color: tokens.foreground),
            ),
          ),
        ),
      ),
      EditSessionState$Finishing() => Stack(
        fit: StackFit.expand,
        children: [
          const ModalBarrier(color: Color(0x99000000), dismissible: false),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                spinner,
                const SizedBox(height: 12),
                EditorButton(
                  label: labels.cancel,
                  tokens: tokens,
                  onPressed: surface.back,
                ),
              ],
            ),
          ),
        ],
      ),
      // The last picture stays until the host takes the surface away.
      EditSessionState$Closed() || EditSessionState$Editing() =>
        const AbsorbPointer(child: SizedBox.expand()),
    };
  }
}
