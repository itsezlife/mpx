import 'package:mpx_editor/mpx_editor.dart';

/// A store that lasts as long as the app; a host keeps it on the device.
final class ExampleMemory implements EditorMemory {
  ExampleMemory._();

  static final ExampleMemory instance = ExampleMemory._();

  final Map<String, String> _values = {};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;
}
