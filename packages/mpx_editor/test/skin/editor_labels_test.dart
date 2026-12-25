import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

void main() {
  test('every tool has a name of its own', () {
    const labels = EditorLabels(brush: 'Pinsel');
    final names = {for (final tool in EditTool.values) labels.nameOf(tool)};

    expect(names, hasLength(EditTool.values.length));
    expect(labels.nameOf(EditTool.brush), 'Pinsel');
  });
}
