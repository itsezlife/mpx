import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_example/moving_stickers.dart';

/// The host's emoji for a text of the editor: the app's Lottie files in the
/// place of the on-screen keyboard, as high as that was.
///
/// A real app has a panel of its own already. What counts here is the way
/// between the two: the panel is there in full before the keyboard goes, and
/// stays until the keyboard is back, so nothing above them moves.
final class EmojiPanel implements EditTextPanel {
  /// A panel of the files [_stickers] draws.
  EmojiPanel(this._stickers);

  static const double _least = 260;

  /// A keyboard that does not come, a hardware one, is not waited for.
  static const Duration _patience = Duration(milliseconds: 500);

  final MovingStickers _stickers;
  final ValueNotifier<bool> _isOpen = ValueNotifier(false);
  final ValueNotifier<double> _extent = ValueNotifier(0);
  EntitiesController? _text;
  double _keyboard = 0;
  Timer? _wait;

  @override
  ValueListenable<bool> get isOpen => _isOpen;

  @override
  ValueListenable<double> get extent => _extent;

  @override
  void open(EntitiesController text, {Rect? anchor}) {
    _wait?.cancel();
    _text = text;
    _extent.value = math.max(_least, _keyboard);
    _isOpen.value = true;
    text.hideKeyboard();
  }

  @override
  void close({required bool toKeyboard}) {
    _wait?.cancel();
    _isOpen.value = false;
    if (toKeyboard) {
      _wait = Timer(_patience, () => _extent.value = 0);
    } else {
      _extent.value = 0;
    }
  }

  // The keyboard is as high as [inset] now.
  void _follow(double inset) {
    if (inset > _keyboard) _keyboard = inset;
    if (_isOpen.value || _extent.value == 0 || inset < _extent.value) return;
    _wait?.cancel();
    _extent.value = 0;
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    // The surface has read the extent for this frame already.
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(inset));
    return ValueListenableBuilder(
      valueListenable: _extent,
      builder: (context, extent, child) => extent == 0
          ? const SizedBox.shrink()
          : Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                height: extent,
                width: double.infinity,
                child: child,
              ),
            ),
      child: Material(
        color: const Color(0xFF1C1C1E),
        child: _Emoji(stickers: _stickers, onChosen: _put, onDelete: _delete),
      ),
    );
  }

  void _put(String path) =>
      _text?.insert('\u{1F600}', picture: HostContentKey(path));

  void _delete() => _text?.deleteBack();

  /// Lets it go, after the editor.
  void dispose() {
    _wait?.cancel();
    _isOpen.dispose();
    _extent.dispose();
  }
}

class _Emoji extends StatefulWidget {
  const _Emoji({
    required this.stickers,
    required this.onChosen,
    required this.onDelete,
  });

  final MovingStickers stickers;
  final ValueChanged<String> onChosen;
  final VoidCallback onDelete;

  @override
  State<_Emoji> createState() => _EmojiState();
}

class _EmojiState extends State<_Emoji> {
  late final Future<List<String>> _files = widget.stickers.files();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _files,
    builder: (context, files) => GridView.extent(
      padding: const EdgeInsets.all(8),
      maxCrossAxisExtent: 56,
      children: [
        for (final path in files.data ?? const <String>[])
          EditorPress(
            label: path.split('/').last,
            shape: const EditorPressShape.row(),
            onPressed: () => widget.onChosen(path),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: _FirstFrame(stickers: widget.stickers, path: path),
            ),
          ),
        EditorPress(
          label: 'Delete',
          shape: const EditorPressShape.row(),
          onPressed: widget.onDelete,
          child: const Icon(Icons.backspace_outlined, color: Colors.white),
        ),
      ],
    ),
  );
}

class _FirstFrame extends StatefulWidget {
  const _FirstFrame({required this.stickers, required this.path});

  final MovingStickers stickers;
  final String path;

  @override
  State<_FirstFrame> createState() => _FirstFrameState();
}

class _FirstFrameState extends State<_FirstFrame> {
  static const int _side = 96;
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final picture = await widget.stickers.pictureOf(
      HostContentKey(widget.path),
      _side,
    );
    if (picture is! HostPicture$Animated) return picture?.dispose();
    try {
      final image = await picture.frameAt(Duration.zero, _side);
      if (!mounted) return image.dispose();
      setState(() => _image = image);
    } finally {
      picture.dispose();
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RawImage(image: _image);
}
