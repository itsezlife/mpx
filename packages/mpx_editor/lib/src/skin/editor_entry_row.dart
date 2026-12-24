import 'package:flutter/material.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';

/// The row of tools on a host's page, where no edit is open yet.
class EditorEntryRow extends StatelessWidget {
  /// Shows [row].
  const EditorEntryRow({required this.row, required this.look, super.key});

  /// What there is.
  final EditEntryRow row;

  /// The look.
  final EditorLook look;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels) = look;
    return Material(
      color: tokens.barFill,
      child: SafeArea(
        top: false,
        child: EditorStrip(
          children: [
            for (final tool in row.tools)
              EditorButton(
                label: labels.nameOf(tool),
                tokens: tokens,
                isAccented: row.edited.contains(EditMode.of(tool)),
                onPressed: row.onEnter == null
                    ? null
                    : () => row.onEnter!(tool),
              ),
            if (row.photoHd case final photoHd?)
              EditorButton(
                label: labels.photoHd,
                tokens: tokens,
                isOn: photoHd,
                onPressed: row.onPhotoHd == null
                    ? null
                    : () => row.onPhotoHd!(!photoHd),
              ),
          ],
        ),
      ),
    );
  }
}
