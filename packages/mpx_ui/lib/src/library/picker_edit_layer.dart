import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_ui/src/library/picker_edit_state.dart';
import 'package:mpx_ui/src/library/picker_editor.dart';

/// The edit surface of a [PickerEditor] over the page the edit was entered
/// from, while there is one: over the viewer and under its chrome, as large
/// as both, so the picture lies where the page has it.
///
/// It also shows the editor's notices, and that an original takes its time to
/// open.
class PickerEditLayer extends StatelessWidget {
  /// Creates the layer.
  const PickerEditLayer({
    required this.editor,
    required this.background,
    required this.bottom,
    super.key,
  });

  /// The editor.
  final PickerEditor editor;

  /// The page's colour behind the picture.
  final Color background;

  /// How much of the bottom the page's bars cover: a notice stands above.
  final ValueListenable<double> bottom;

  /// How long the original takes to open, or the edit to be made, before the
  /// layer says so.
  static const Duration patience = Duration(milliseconds: 300);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([editor.state, editor.notice, bottom]),
    builder: (context, _) {
      final skin = editor.skinOf(context);
      return Stack(
        fit: StackFit.expand,
        children: [
          switch (editor.state.value) {
            PickerEditState$Open(:final surface, :final endsItself) =>
              EditSurface(
                key: ObjectKey(surface),
                controller: surface,
                skin: skin,
                // The picture lies as on the page until a tool is open.
                padding: EdgeInsets.zero,
                policy: editor.policy,
                background: background,
                // The page has the row; once the edit does not end by itself,
                // the skin's own says how.
                toolRow: endsItself ? const SizedBox.shrink() : null,
                coverDelay: patience,
              ),
            PickerEditState$Opening() => const _Opening(),
            PickerEditState$Idle() ||
            PickerEditState$Busy() => const SizedBox.shrink(),
          },
          if (editor.notice.value case final notice?)
            Positioned(
              left: skin.noticeMargin,
              right: skin.noticeMargin,
              bottom: bottom.value + skin.noticeMargin,
              child: EditorTextRoot.wrap(
                context,
                Semantics(
                  key: ObjectKey(notice),
                  liveRegion: true,
                  child: skin.buildNotice(context, notice),
                ),
              ),
            ),
        ],
      );
    },
  );
}

// Nothing for the moment most originals take, then a spinner.
class _Opening extends StatefulWidget {
  const _Opening();

  @override
  State<_Opening> createState() => _OpeningState();
}

class _OpeningState extends State<_Opening> {
  late final Timer _delay;

  @override
  void initState() {
    super.initState();
    _delay = Timer(PickerEditLayer.patience, () => setState(() {}));
  }

  @override
  void dispose() {
    _delay.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _delay.isActive
      ? const SizedBox.shrink()
      : const IgnorePointer(
          child: Center(
            child: MediaStatusControl(status: MediaStatus.spinner()),
          ),
        );
}
