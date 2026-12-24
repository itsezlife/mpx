import 'package:flutter/material.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';

/// A word to the user.
class EditorNotice extends StatelessWidget {
  /// Shows [notice].
  const EditorNotice({required this.notice, required this.look, super.key});

  /// What it is about.
  final EditNotice notice;

  /// The look.
  final EditorLook look;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels) = look;
    return Center(
      heightFactor: 1,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tokens.prompt,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              switch (notice) {
                EditNotice$Text(:final text) => text,
                EditNotice$NotOpened(:final error) => labels.notOpenedFor(
                  error,
                ),
                EditNotice$NotRestored() => labels.notRestored,
                EditNotice$NotFinished() => labels.notFinished,
                EditNotice$PaintFull() => labels.paintFull,
                EditNotice$NotCutOut() => labels.notCutOut,
                EditNotice$VideoRefused() => labels.videoTooLarge,
                EditNotice$MotionLost(:final loss) => switch (loss) {
                  MotionLoss.still => labels.motionStill,
                  MotionLoss.order => labels.motionReordered,
                },
              },
              textAlign: TextAlign.center,
              style: DefaultTextStyle.of(
                context,
              ).style.copyWith(color: tokens.foreground),
            ),
          ),
        ),
      ),
    );
  }
}
