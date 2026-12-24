import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/color/color_codec.dart';
import 'package:mpx_editor/src/policy/editor_memory.dart';

/// The colours that are remembered in the host's [EditorMemory]: the last ones
/// chosen by hand, and the one of a tool that has a single colour.
///
/// The brushes have one each, with their size: `PaintController` keeps those.
///
/// What cannot be read or kept is reported and otherwise as if it had not
/// been there: a preference must not stop an edit.
final class ColorMemory {
  /// Creates the memory over [store]; without one nothing is remembered.
  const ColorMemory(this.store);

  /// The name of the text tool for [colorOf] and [keep].
  static const String text = 'text';

  /// What text is written in before the user chose anything.
  static const EditColor standardText = EditColor(0xFFFFFFFF);

  static const String _recents = 'color.recents';

  /// The host's store.
  final EditorMemory? store;

  /// The colour [tool] had last; null when there is none.
  Future<EditColor?> colorOf(String tool) async =>
      (await _read('$tool.color'))?.firstOrNull;

  /// Keeps [color] as the one of [tool].
  Future<void> keep(String tool, EditColor color) =>
      _write('$tool.color', [color]);

  /// The last colours chosen, the newest first; null when there are none.
  Future<List<EditColor>?> recents() => _read(_recents);

  /// Keeps [colors] as the last ones chosen.
  Future<void> keepRecents(List<EditColor> colors) => _write(_recents, colors);

  Future<List<EditColor>?> _read(String key) => _guarded('read', () async {
    final kept = await store?.read(key);
    return kept == null ? null : const ColorListCodec().decode(kept);
  });

  Future<void> _write(String key, List<EditColor> colors) => _guarded(
    'keep',
    () async => store?.write(key, const ColorListCodec().encode(colors)),
  );

  static Future<T?> _guarded<T>(String what, Future<T?> Function() call) async {
    try {
      return await call();
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'mpx_editor',
          context: ErrorDescription('while trying to $what a colour'),
        ),
      );
      return null;
    }
  }
}
