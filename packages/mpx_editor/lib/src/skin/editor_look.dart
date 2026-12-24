import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/skin/editor_labels.dart';
import 'package:mpx_editor/src/skin/editor_motion.dart';
import 'package:mpx_editor/src/skin/editor_tokens.dart';

/// What the parts of the preset skin are drawn and worded with.
@immutable
final class EditorLook {
  /// Creates a look; the defaults are the preset's.
  const EditorLook({
    this.tokens = const EditorTokens(),
    this.labels = const EditorLabels(),
    this.motion = const EditorMotion(),
  });

  /// The colours and the type.
  final EditorTokens tokens;

  /// The words.
  final EditorLabels labels;

  /// The movements.
  final EditorMotion motion;
}
