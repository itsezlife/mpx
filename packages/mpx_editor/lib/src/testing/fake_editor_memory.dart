import 'package:mpx_editor/src/policy/editor_memory.dart';

/// An [EditorMemory] in a map.
final class FakeEditorMemory implements EditorMemory {
  /// Creates the memory, holding [values] from the start.
  FakeEditorMemory([Map<String, String> values = const {}])
    : values = {...values};

  /// What is kept, by key.
  final Map<String, String> values;

  /// Every key written, in order.
  final List<String> writes = [];

  /// Fails every call with this, while it is set.
  Exception? failure;

  @override
  Future<String?> read(String key) async {
    if (failure case final failure?) throw failure;
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    if (failure case final failure?) throw failure;
    writes.add(key);
    values[key] = value;
  }
}
