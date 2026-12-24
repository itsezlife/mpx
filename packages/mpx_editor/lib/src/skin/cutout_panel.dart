import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';

/// The cutout's controls: none yet, no engine is there to work with.
class EditorCutoutPanel extends EditModePanel {
  /// Creates the panel.
  const EditorCutoutPanel(this.look);

  /// The look.
  final EditorLook look;

  @override
  bool isOffered(EditSurfaceController surface) => false;
}
