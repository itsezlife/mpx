import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/color/color_codec.dart';
import 'package:mpx_editor/src/policy/policy.dart';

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

  Future<List<EditColor>?> _read(String key) =>
      EditOp.memoryFailed.guard(what: 'colour', () async {
        final kept = await store?.read(key);
        return kept == null ? null : const ColorListCodec().decode(kept);
      });

  Future<void> _write(String key, List<EditColor> colors) =>
      EditOp.memoryFailed.guard(
        what: 'colour',
        () async => store?.write(key, const ColorListCodec().encode(colors)),
      );
}
